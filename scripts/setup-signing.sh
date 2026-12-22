#!/bin/zsh
# 生成一个本机专用的自签名代码签名证书，放进单独的钥匙串（不碰登录钥匙串、不改系统信任设置）。
# 只需要跑一次。之后 scripts/build.sh 会自动用它签名，签名身份每次都一样，
# 系统权限（屏幕录制等）就不会因为重新编译而失效。
#
# 钥匙串：~/Library/Keychains/maclings-signing.keychain-db
# 它的密码写在下面，只用来让脚本无人值守地解锁；这把钥匙只用于本机开发签名，不要拿去发布。
set -euo pipefail

keychain="$HOME/Library/Keychains/maclings-signing.keychain-db"
# 口令直接写在这里、随仓库公开，没有实际危害：这是本脚本自己建的独立钥匙串，里面只有一张自签名的开发证书。
# 它和登录钥匙串无关，也和发布证书（Maclings-CodeSigning，在登录钥匙串里）无关。
password="maclings-dev-signing"
name="Maclings Dev Signing"

if [[ -f "$keychain" ]]; then
    print "钥匙串已经存在：$keychain"
    security find-certificate -c "$name" -Z "$keychain" | grep SHA-1
    exit 0
fi

work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT

cat > "$work/cert.cnf" <<CNF
[req]
distinguished_name = dn
x509_extensions = ext
prompt = no
[dn]
CN = $name
[ext]
basicConstraints = critical,CA:false
keyUsage = critical,digitalSignature
extendedKeyUsage = critical,codeSigning
CNF

# 有效期 20 年，免得哪天过期权限又失效
openssl req -x509 -newkey rsa:2048 -nodes -days 7300 -config "$work/cert.cnf" \
    -keyout "$work/k" -out "$work/c" 2>/dev/null
openssl pkcs12 -export -legacy -inkey "$work/k" -in "$work/c" -name "$name" \
    -passout pass:"$password" -out "$work/bundle" 2>/dev/null \
  || openssl pkcs12 -export -inkey "$work/k" -in "$work/c" -name "$name" \
    -passout pass:"$password" -out "$work/bundle"

security create-keychain -p "$password" "$keychain"
security set-keychain-settings "$keychain"   # 不自动上锁
security unlock-keychain -p "$password" "$keychain"
security import "$work/bundle" -k "$keychain" -f pkcs12 -P "$password" -T /usr/bin/codesign
# 让 codesign 用私钥时不弹窗
security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$password" "$keychain" >/dev/null

print "已生成：$keychain"
security find-certificate -c "$name" -Z "$keychain" | grep SHA-1
