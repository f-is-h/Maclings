#!/usr/bin/env python3
"""查源码里 `#if DEBUG` 之外的字符串字面量有没有调试用的字样（会编进正式版）。

用法：python3 scripts/check-debug-strings.py
有问题时逐条打印 文件:行号 并以 1 退出。

为什么要查源码：正式版是 -O 编译的，Swift 会把 15 个字节以内的字符串折成指令里的立即数，
对二进制按字节搜搜不到（"表演"、"（假装）"、MACLINGS_LOG 这类短的都搜不到）。
scripts/check-release.sh 对二进制的搜索只能抓到长字符串和本机路径，短的靠这里。
"""
import os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
# 调试用环境变量的前缀、调试菜单的字样
PATTERNS = ["MACLINGS_", "表演", "假装", "（调试"]


def strip_comment(line):
    """去掉行尾的 // 注释（字符串里的 // 不算）"""
    in_str = False
    i = 0
    while i < len(line):
        c = line[i]
        if c == "\\" and in_str:
            i += 2
            continue
        if c == '"':
            in_str = not in_str
        elif not in_str and line.startswith("//", i):
            return line[:i]
        i += 1
    return line


def scan(path):
    problems = []
    stack = []  # 每层条件编译：这一段是不是只在 DEBUG 里
    in_block_comment = False
    with open(path, encoding="utf-8") as f:
        for n, raw in enumerate(f, 1):
            line = raw.strip()
            if in_block_comment:
                if "*/" in line:
                    in_block_comment = False
                continue
            if line.startswith("/*"):
                in_block_comment = "*/" not in line
                continue
            if line.startswith("#if"):
                stack.append(re.fullmatch(r"#if\s+DEBUG", line) is not None)
                continue
            if line.startswith("#else") or line.startswith("#elseif"):
                if stack:
                    stack[-1] = False
                continue
            if line.startswith("#endif"):
                if stack:
                    stack.pop()
                continue
            if any(stack):
                continue
            # 不逐个切字符串：插值里还能再套字符串（"\\(x ? "甲" : "乙")"），切不准。
            # 去掉注释以后这一行有字符串、又出现了这些字样，就算
            code = strip_comment(raw)
            if '"' in code:
                for p in PATTERNS:
                    if p in code:
                        problems.append((n, p, code.strip()))
    return problems


def main():
    bad = 0
    src = os.path.join(ROOT, "Sources")
    for d, _, files in sorted(os.walk(src)):
        for name in sorted(files):
            if not name.endswith(".swift"):
                continue
            path = os.path.join(d, name)
            for n, p, lit in scan(path):
                print(f"{os.path.relpath(path, ROOT)}:{n}: #if DEBUG 之外的字符串里有「{p}」：{lit[:60]}")
                bad += 1
    if bad:
        print(f"共 {bad} 处：调试用的文字要包在 #if DEBUG 里")
        return 1
    print("源码检查通过：#if DEBUG 之外没有调试用的字样")
    return 0


if __name__ == "__main__":
    sys.exit(main())
