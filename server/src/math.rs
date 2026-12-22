//! Minimale Vektor- und Zufallshilfen.

#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct V3 {
    pub x: f32,
    pub y: f32,
    pub z: f32,
}

pub const fn v3(x: f32, y: f32, z: f32) -> V3 {
    V3 { x, y, z }
}

impl V3 {
    pub fn add(self, o: V3) -> V3 {
        v3(self.x + o.x, self.y + o.y, self.z + o.z)
    }
    pub fn sub(self, o: V3) -> V3 {
        v3(self.x - o.x, self.y - o.y, self.z - o.z)
    }
    pub fn scale(self, s: f32) -> V3 {
        v3(self.x * s, self.y * s, self.z * s)
    }
    pub fn len(self) -> f32 {
        (self.x * self.x + self.y * self.y + self.z * self.z).sqrt()
    }
    pub fn len_xz(self) -> f32 {
        (self.x * self.x + self.z * self.z).sqrt()
    }
    pub fn norm(self) -> V3 {
        let l = self.len();
        if l < 1e-6 {
            v3(0.0, 0.0, -1.0)
        } else {
            self.scale(1.0 / l)
        }
    }
    pub fn lerp(self, o: V3, t: f32) -> V3 {
        self.add(o.sub(self).scale(t))
    }
}

/// Blickrichtung wie in Godot: yaw 0 = -z, positives yaw dreht nach links, pitch nach oben.
pub fn dir_from(yaw: f32, pitch: f32) -> V3 {
    let cp = pitch.cos();
    v3(-yaw.sin() * cp, pitch.sin(), -yaw.cos() * cp)
}

pub fn yaw_pitch_to(from: V3, to: V3) -> (f32, f32) {
    let d = to.sub(from);
    let yaw = (-d.x).atan2(-d.z);
    let pitch = d.y.atan2(d.len_xz().max(1e-6));
    (yaw, pitch)
}

pub fn wrap_angle(a: f32) -> f32 {
    let tau = std::f32::consts::TAU;
    let mut a = a % tau;
    if a > std::f32::consts::PI {
        a -= tau;
    } else if a < -std::f32::consts::PI {
        a += tau;
    }
    a
}

pub fn turn_towards(current: f32, target: f32, max_step: f32) -> f32 {
    let d = wrap_angle(target - current);
    wrap_angle(current + d.clamp(-max_step, max_step))
}

/// Deterministischer xorshift-Generator.
#[derive(Clone)]
pub struct Rng(u64);

impl Rng {
    pub fn new(seed: u64) -> Self {
        Rng(seed.wrapping_mul(0x9E37_79B9_7F4A_7C15) | 1)
    }
    pub fn next_u64(&mut self) -> u64 {
        let mut x = self.0;
        x ^= x << 13;
        x ^= x >> 7;
        x ^= x << 17;
        self.0 = x;
        x
    }
    /// Gleichverteilt in [0, 1).
    pub fn unit(&mut self) -> f32 {
        (self.next_u64() >> 40) as f32 / (1u64 << 24) as f32
    }
    pub fn range(&mut self, lo: f32, hi: f32) -> f32 {
        lo + (hi - lo) * self.unit()
    }
}

/// Strahl gegen achsparallelen Quader; liefert Eintrittsdistanz.
pub fn ray_aabb(o: V3, d: V3, min: V3, max: V3) -> Option<f32> {
    let mut t0 = 0.0f32;
    let mut t1 = f32::MAX;
    for (o, d, lo, hi) in [(o.x, d.x, min.x, max.x), (o.y, d.y, min.y, max.y), (o.z, d.z, min.z, max.z)] {
        if d.abs() < 1e-8 {
            if o < lo || o > hi {
                return None;
            }
        } else {
            let mut a = (lo - o) / d;
            let mut b = (hi - o) / d;
            if a > b {
                std::mem::swap(&mut a, &mut b);
            }
            t0 = t0.max(a);
            t1 = t1.min(b);
            if t0 > t1 {
                return None;
            }
        }
    }
    Some(t0)
}
