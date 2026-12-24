//! Passwortprüfung ohne Übertragung des Passworts: Passwort → Grundschlüssel (langsam) → Siegel je
//! Client → Nachweis je Beitritt und Adminbefehl über eine einmalige Challenge.
//! Gegenstück: `client/scripts/seal.gd`. Eigene Umsetzung, weil der Server ohne externe Crates auskommt.

use std::collections::hash_map::RandomState;
use std::hash::{BuildHasher, Hasher};
use std::time::{SystemTime, UNIX_EPOCH};

pub const CHALLENGE_BYTES: usize = 16;
pub const PROOF_BYTES: usize = 32;
pub type Challenge = [u8; CHALLENGE_BYTES];
pub type Proof = [u8; PROOF_BYTES];

/// Kennung, die sich ein Client je Server und Zweck auswürfelt.
pub type Id = [u8; CHALLENGE_BYTES];

/// Der Zweck trennt beide Siegel, damit keines als das andere gilt.
pub const JOIN: &[u8] = b"coastzero join";
pub const ADMIN: &[u8] = b"coastzero admin";
/// Fest, weil beide Seiten den Grundschlüssel vorab rechnen; verschieden sind erst die Siegel.
const SALT: &[u8] = b"coastzero password";
const ROUNDS: u32 = 600_000;
const BLOCK: usize = 64;

const H: [u32; 8] = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19];
#[rustfmt::skip]
const K: [u32; 64] = [
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
];

fn compress(h: &mut [u32; 8], block: &[u8]) {
    let mut w = [0u32; 64];
    for (v, b) in w.iter_mut().zip(block.chunks_exact(4)) {
        *v = u32::from_be_bytes([b[0], b[1], b[2], b[3]]);
    }
    for i in 16..64 {
        let s0 = w[i - 15].rotate_right(7) ^ w[i - 15].rotate_right(18) ^ w[i - 15] >> 3;
        let s1 = w[i - 2].rotate_right(17) ^ w[i - 2].rotate_right(19) ^ w[i - 2] >> 10;
        w[i] = w[i - 16].wrapping_add(s0).wrapping_add(w[i - 7]).wrapping_add(s1);
    }
    let [mut a, mut b, mut c, mut d, mut e, mut f, mut g, mut hh] = *h;
    for i in 0..64 {
        let s1 = e.rotate_right(6) ^ e.rotate_right(11) ^ e.rotate_right(25);
        let t1 = hh.wrapping_add(s1).wrapping_add((e & f) ^ (!e & g)).wrapping_add(K[i]).wrapping_add(w[i]);
        let s0 = a.rotate_right(2) ^ a.rotate_right(13) ^ a.rotate_right(22);
        let t2 = s0.wrapping_add((a & b) ^ (a & c) ^ (b & c));
        (hh, g, f, e, d, c, b, a) = (g, f, e, d.wrapping_add(t1), c, b, a, t1.wrapping_add(t2));
    }
    for (v, add) in h.iter_mut().zip([a, b, c, d, e, f, g, hh]) {
        *v = v.wrapping_add(add);
    }
}

fn bytes(h: &[u32; 8]) -> Proof {
    let mut out = [0; PROOF_BYTES];
    for (o, v) in out.chunks_exact_mut(4).zip(h) {
        o.copy_from_slice(&v.to_be_bytes());
    }
    out
}

/// SHA-256 (FIPS 180-4) über die aneinandergehängten Teile.
fn sha256(parts: &[&[u8]]) -> Proof {
    let mut data = parts.concat();
    let bits = data.len() as u64 * 8;
    data.push(0x80);
    while data.len() % BLOCK != BLOCK - 8 {
        data.push(0);
    }
    data.extend_from_slice(&bits.to_be_bytes());
    let mut h = H;
    for block in data.chunks_exact(BLOCK) {
        compress(&mut h, block);
    }
    bytes(&h)
}

/// Schlüssel auf Blocklänge, wie ihn HMAC verlangt.
fn key_block(key: &[u8]) -> [u8; BLOCK] {
    let mut block = [0u8; BLOCK];
    if key.len() > BLOCK {
        block[..PROOF_BYTES].copy_from_slice(&sha256(&[key]));
    } else {
        block[..key.len()].copy_from_slice(key);
    }
    block
}

/// HMAC-SHA256 (RFC 2104).
fn hmac(key: &[u8], parts: &[&[u8]]) -> Proof {
    let block = key_block(key);
    let inner = sha256(&[&block.map(|b| b ^ 0x36), &parts.concat()]);
    sha256(&[&block.map(|b| b ^ 0x5c), &inner])
}

/// Erster Block von PBKDF2-HMAC-SHA256 (RFC 8018). Der Zustand nach dem Schlüsselblock wird
/// wiederverwendet, das halbiert die Arbeit gegenüber einzelnen HMACs.
fn pbkdf2(password: &[u8], salt: &[u8], rounds: u32) -> Proof {
    let key = key_block(password);
    let (mut inner, mut outer) = (H, H);
    compress(&mut inner, &key.map(|b| b ^ 0x36));
    compress(&mut outer, &key.map(|b| b ^ 0x5c));
    // Ein Hashwert mit Auffüllung; davor lag schon der Schlüsselblock.
    let mut block = [0u8; BLOCK];
    block[PROOF_BYTES] = 0x80;
    block[BLOCK - 8..].copy_from_slice(&((BLOCK + PROOF_BYTES) as u64 * 8).to_be_bytes());
    let mut u = hmac(password, &[salt, &1u32.to_be_bytes()]);
    let mut out = u;
    for _ in 1..rounds {
        for start in [inner, outer] {
            block[..PROOF_BYTES].copy_from_slice(&u);
            let mut h = start;
            compress(&mut h, &block);
            u = bytes(&h);
        }
        for (o, v) in out.iter_mut().zip(u) {
            *o ^= v;
        }
    }
    out
}

/// Grundschlüssel eines Passworts. Absichtlich langsam, damit Durchprobieren teuer ist; der Server
/// rechnet ihn nur einmal beim Start.
pub fn base_key(password: &str) -> Proof {
    pbkdf2(password.as_bytes(), SALT, ROUNDS)
}

/// Siegel eines Clients: Damit weist er das Passwort nach, ohne es aufzuheben. Es gilt nur für diesen
/// Zweck und diese Kennung.
pub fn seal(base: &Proof, purpose: &[u8], id: &Id) -> Proof {
    hmac(base, &[purpose, id])
}

/// Einmaliger Nachweis, dass der Client sein Siegel kennt. `command` ist beim Beitritt leer und sonst
/// das ADMIN-Paket ab der Nummer bis vor den Nachweis.
pub fn proof(seal: &Proof, nonce: u32, challenge: &Challenge, command: &[u8]) -> Proof {
    hmac(seal, &[&nonce.to_le_bytes(), challenge, command])
}

/// Vergleicht immer alle Bytes, damit die Dauer nichts über die richtigen verrät.
pub fn same(a: &[u8], b: &Proof) -> bool {
    a.len() == b.len() && a.iter().zip(b).fold(0, |diff, (x, y)| diff | (x ^ y)) == 0
}

/// Unvorhersehbare Challenge. `RandomState` ist der einzige Zugang der Standardbibliothek zum Zufall
/// des Betriebssystems.
pub fn challenge() -> Challenge {
    let mut seed = vec![];
    for i in 0..4 {
        let mut hasher = RandomState::new().build_hasher();
        hasher.write_u64(i);
        seed.extend_from_slice(&hasher.finish().to_le_bytes());
    }
    let now = SystemTime::now().duration_since(UNIX_EPOCH).map_or(0, |d| d.as_nanos());
    let hash = sha256(&[&seed, &now.to_le_bytes()]);
    std::array::from_fn(|i| hash[i])
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{b:02x}")).collect()
    }

    #[test]
    fn sha256_matches_the_fips_examples() {
        assert_eq!(hex(&sha256(&[b""])), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855");
        assert_eq!(hex(&sha256(&[b"a", b"bc"])), "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad");
        assert_eq!(hex(&sha256(&[b"abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"])), "248d6a61d20638b8e5c026930c3e6039a33ce45964ff2167f6ecedd419db06c1");
    }

    #[test]
    fn hmac_matches_rfc_4231() {
        assert_eq!(hex(&hmac(&[0x0b; 20], &[b"Hi There"])), "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7");
        assert_eq!(hex(&hmac(b"Jefe", &[b"what do ya want ", b"for nothing?"])), "5bdcc146bf60754e6a042426089575c75a003f089d2739839dec58b964ec3843");
        let long = b"Test Using Larger Than Block-Size Key - Hash Key First";
        assert_eq!(hex(&hmac(&[0xaa; 131], &[long])), "60e431591ee0b67f0d8a26aacbf5b77f8e0bc6213728c5140546040f0ee37f54");
    }

    #[test]
    fn pbkdf2_matches_known_values() {
        assert_eq!(hex(&pbkdf2(b"password", b"salt", 1)), "120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b");
        assert_eq!(hex(&pbkdf2(b"password", b"salt", 4096)), "c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a");
        assert_eq!(hex(&pbkdf2(&[0xaa; 70], SALT, 3)), "e03eaccf10581beeaa51c704d1d5de26a5181ac27876548be6b55f8d717b7103");
    }

    #[test]
    fn proofs_depend_on_everything_they_cover() {
        let (base, id, c) = ([1; 32], [2; 16], challenge());
        let join = seal(&base, JOIN, &id);
        for other in [seal(&[3; 32], JOIN, &id), seal(&base, ADMIN, &id), seal(&base, JOIN, &[3; 16])] {
            assert!(!same(&join, &other));
        }
        let given = proof(&join, 1, &c, &[1, 2]);
        assert!(same(&given, &proof(&join, 1, &c, &[1, 2])));
        for other in [proof(&base, 1, &c, &[1, 2]), proof(&join, 2, &c, &[1, 2]), proof(&join, 1, &challenge(), &[1, 2]), proof(&join, 1, &c, &[1, 3])] {
            assert!(!same(&given, &other));
        }
        assert!(!same(&given[..31], &given) && !same(&[], &given));
    }
}
