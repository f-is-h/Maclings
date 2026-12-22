import AppKit

// 宠物的即时反应和粒子特效（爱心、灰尘、汗、Zz）。

extension Pet {
    // MARK: - 反应

    func react(_ kind: ReactionKind, _ duration: Double) {
        reaction = Reaction(kind: kind, remaining: duration)
        switch kind {
        case .dizzy, .surprised, .grumpy, .petted:
            brain.cancel(self)
        case .happy:
            break
        }
        switch kind {
        case .surprised:
            spawnSweat()
            if isGrounded { hop(vy: 280, vx: 0) }
        case .grumpy:
            spawnSweat()
        case .petted:
            heartTimer = 0
            squash.velocity -= 2
        default:
            break
        }
    }

    // MARK: - 特效

    func spawnHearts(_ count: Int) {
        for _ in 0..<count {
            particles.append(Particle(kind: .heart,
                                      pos: CGPoint(x: .random(in: -12...12), y: metrics.height * 0.9),
                                      vel: CGVector(dx: .random(in: -20...20), dy: 45),
                                      life: 1.2, size: 7))
        }
    }

    func spawnDust(count: Int) {
        for i in 0..<count {
            let side: CGFloat = i % 2 == 0 ? 1 : -1
            particles.append(Particle(kind: .dust,
                                      pos: CGPoint(x: side * .random(in: 4...metrics.bodyWidth * 0.45), y: 3),
                                      vel: CGVector(dx: side * .random(in: 40...120), dy: .random(in: 10...40)),
                                      life: 0.5, size: .random(in: 4...7)))
        }
    }

    func spawnSweat() {
        let side: CGFloat = facing.target
        particles.append(Particle(kind: .sweat,
                                  pos: CGPoint(x: side * metrics.bodyWidth * 0.45, y: metrics.height * 0.9),
                                  vel: CGVector(dx: side * 25, dy: 20),
                                  life: 0.7, size: 3.5))
    }

    func updateParticles(_ dt: Double) {
        if isSleeping {
            zzzTimer -= dt
            if zzzTimer <= 0 {
                zzzTimer = 0.95
                let side: CGFloat = facing.target
                particles.append(Particle(kind: .zzz,
                                          pos: CGPoint(x: side * metrics.bodyWidth * 0.3, y: metrics.height * 0.95),
                                          vel: CGVector(dx: side * 12, dy: 22),
                                          life: 2.2, size: .random(in: 9...12)))
            }
        }
        let fdt = CGFloat(dt)
        for i in particles.indices {
            particles[i].age += dt
            particles[i].pos = particles[i].pos + particles[i].vel * fdt
            if particles[i].kind == .dust { particles[i].vel = particles[i].vel * 0.9 }
            if particles[i].kind == .sweat { particles[i].vel.dy -= 120 * fdt }
        }
        particles.removeAll { $0.age >= $0.life }
    }
}
