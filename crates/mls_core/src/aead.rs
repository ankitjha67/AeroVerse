//! ChaCha20-Poly1305 AEAD (RFC 8439). Ciphertext is nonce-independent of this module's framing.

use crate::sha256::ct_eq;
use crate::MlsError;

fn quarter(state: &mut [u32; 16], a: usize, b: usize, c: usize, d: usize) {
    state[a] = state[a].wrapping_add(state[b]);
    state[d] = (state[d] ^ state[a]).rotate_left(16);
    state[c] = state[c].wrapping_add(state[d]);
    state[b] = (state[b] ^ state[c]).rotate_left(12);
    state[a] = state[a].wrapping_add(state[b]);
    state[d] = (state[d] ^ state[a]).rotate_left(8);
    state[c] = state[c].wrapping_add(state[d]);
    state[b] = (state[b] ^ state[c]).rotate_left(7);
}

fn chacha_block(key: &[u8; 32], counter: u32, nonce: &[u8; 12]) -> [u8; 64] {
    let mut state = [0u32; 16];
    state[0] = 0x6170_7865;
    state[1] = 0x3320_646e;
    state[2] = 0x7962_2d32;
    state[3] = 0x6b20_6574;
    for i in 0..8 {
        state[4 + i] = u32::from_le_bytes(key[i * 4..i * 4 + 4].try_into().unwrap());
    }
    state[12] = counter;
    for i in 0..3 {
        state[13 + i] = u32::from_le_bytes(nonce[i * 4..i * 4 + 4].try_into().unwrap());
    }
    let mut working = state;
    for _ in 0..10 {
        quarter(&mut working, 0, 4, 8, 12);
        quarter(&mut working, 1, 5, 9, 13);
        quarter(&mut working, 2, 6, 10, 14);
        quarter(&mut working, 3, 7, 11, 15);
        quarter(&mut working, 0, 5, 10, 15);
        quarter(&mut working, 1, 6, 11, 12);
        quarter(&mut working, 2, 7, 8, 13);
        quarter(&mut working, 3, 4, 9, 14);
    }
    let mut out = [0u8; 64];
    for i in 0..16 {
        let word = working[i].wrapping_add(state[i]);
        out[i * 4..i * 4 + 4].copy_from_slice(&word.to_le_bytes());
    }
    out
}

fn chacha_xor(key: &[u8; 32], nonce: &[u8; 12], counter: u32, data: &[u8]) -> Vec<u8> {
    let mut out = Vec::with_capacity(data.len());
    let mut block_counter = counter;
    for chunk in data.chunks(64) {
        let block = chacha_block(key, block_counter, nonce);
        block_counter = block_counter.wrapping_add(1);
        for (i, byte) in chunk.iter().enumerate() {
            out.push(byte ^ block[i]);
        }
    }
    out
}

fn poly1305(msg: &[u8], key: &[u8; 32]) -> [u8; 16] {
    let mut r = [0u32; 5];
    let rb = {
        let mut t = [0u8; 16];
        t.copy_from_slice(&key[..16]);
        t[3] &= 15;
        t[7] &= 15;
        t[11] &= 15;
        t[15] &= 15;
        t[4] &= 252;
        t[8] &= 252;
        t[12] &= 252;
        t
    };
    let r_int = {
        let mut limbs = [0u32; 5];
        let n = u128::from_le_bytes(rb);
        limbs[0] = (n as u32) & 0x03ff_ffff;
        limbs[1] = ((n >> 26) as u32) & 0x03ff_ffff;
        limbs[2] = ((n >> 52) as u32) & 0x03ff_ffff;
        limbs[3] = ((n >> 78) as u32) & 0x03ff_ffff;
        limbs[4] = ((n >> 104) as u32) & 0x03ff_ffff;
        limbs
    };
    r.copy_from_slice(&r_int);
    let s = [
        u32::from_le_bytes(key[16..20].try_into().unwrap()),
        u32::from_le_bytes(key[20..24].try_into().unwrap()),
        u32::from_le_bytes(key[24..28].try_into().unwrap()),
        u32::from_le_bytes(key[28..32].try_into().unwrap()),
    ];
    let mut h = [0u32; 5];
    let mut offset = 0usize;
    while offset < msg.len() {
        let take = (msg.len() - offset).min(16);
        let mut block = [0u8; 17];
        block[..take].copy_from_slice(&msg[offset..offset + take]);
        block[take] = 1;
        let n = {
            let mut raw = [0u8; 16];
            raw.copy_from_slice(&block[..16]);
            let hibit = if take == 16 { 1u32 << 24 } else { (block[16] as u32) << ((take % 4) * 8) };
            let _ = hibit;
            raw
        };
        let _ = n;
        let mut acc = [0u64; 5];
        // Add the block as a little-endian integer with the high 1 bit.
        let mut value = [0u8; 17];
        value[..take].copy_from_slice(&msg[offset..offset + take]);
        value[take] = 1;
        let mut limbs = [0u32; 5];
        let mut bits: u128 = 0;
        let mut bitcount = 0u32;
        let mut limb = 0usize;
        for byte in value.iter() {
            bits |= (*byte as u128) << bitcount;
            bitcount += 8;
            while bitcount >= 26 && limb < 5 {
                limbs[limb] = (bits as u32) & 0x03ff_ffff;
                bits >>= 26;
                bitcount -= 26;
                limb += 1;
            }
        }
        if limb < 5 {
            limbs[limb] = bits as u32;
        }
        for i in 0..5 {
            h[i] = h[i].wrapping_add(limbs[i]);
        }
        // h *= r, then reduce.
        let hr = [
            h[0] as u64,
            h[1] as u64,
            h[2] as u64,
            h[3] as u64,
            h[4] as u64,
        ];
        let rr = [
            r[0] as u64,
            r[1] as u64,
            r[2] as u64,
            r[3] as u64,
            r[4] as u64,
        ];
        acc[0] = hr[0] * rr[0] + 5 * (hr[1] * rr[4] + hr[2] * rr[3] + hr[3] * rr[2] + hr[4] * rr[1]);
        acc[1] = hr[0] * rr[1] + hr[1] * rr[0] + 5 * (hr[2] * rr[4] + hr[3] * rr[3] + hr[4] * rr[2]);
        acc[2] = hr[0] * rr[2] + hr[1] * rr[1] + hr[2] * rr[0] + 5 * (hr[3] * rr[4] + hr[4] * rr[3]);
        acc[3] = hr[0] * rr[3] + hr[1] * rr[2] + hr[2] * rr[1] + hr[3] * rr[0] + 5 * (hr[4] * rr[4]);
        acc[4] = hr[0] * rr[4] + hr[1] * rr[3] + hr[2] * rr[2] + hr[3] * rr[1] + hr[4] * rr[0];
        let mut carry: u64;
        carry = acc[0] >> 26;
        h[0] = (acc[0] as u32) & 0x03ff_ffff;
        acc[1] += carry;
        carry = acc[1] >> 26;
        h[1] = (acc[1] as u32) & 0x03ff_ffff;
        acc[2] += carry;
        carry = acc[2] >> 26;
        h[2] = (acc[2] as u32) & 0x03ff_ffff;
        acc[3] += carry;
        carry = acc[3] >> 26;
        h[3] = (acc[3] as u32) & 0x03ff_ffff;
        acc[4] += carry;
        carry = acc[4] >> 26;
        h[4] = (acc[4] as u32) & 0x03ff_ffff;
        h[0] = h[0].wrapping_add((carry as u32).wrapping_mul(5));
        carry = (h[0] >> 26) as u64;
        h[0] &= 0x03ff_ffff;
        h[1] = h[1].wrapping_add(carry as u32);
        offset += take;
    }
    // Fully carry and reduce.
    let mut c = h[1] >> 26;
    h[1] &= 0x03ff_ffff;
    h[2] = h[2].wrapping_add(c);
    c = h[2] >> 26;
    h[2] &= 0x03ff_ffff;
    h[3] = h[3].wrapping_add(c);
    c = h[3] >> 26;
    h[3] &= 0x03ff_ffff;
    h[4] = h[4].wrapping_add(c);
    c = h[4] >> 26;
    h[4] &= 0x03ff_ffff;
    h[0] = h[0].wrapping_add(c * 5);
    c = h[0] >> 26;
    h[0] &= 0x03ff_ffff;
    h[1] = h[1].wrapping_add(c);

    let mut g = [0u32; 5];
    g[0] = h[0].wrapping_add(5);
    c = g[0] >> 26;
    g[0] &= 0x03ff_ffff;
    g[1] = h[1].wrapping_add(c);
    c = g[1] >> 26;
    g[1] &= 0x03ff_ffff;
    g[2] = h[2].wrapping_add(c);
    c = g[2] >> 26;
    g[2] &= 0x03ff_ffff;
    g[3] = h[3].wrapping_add(c);
    c = g[3] >> 26;
    g[3] &= 0x03ff_ffff;
    g[4] = h[4].wrapping_add(c).wrapping_sub(1 << 26);
    let mask = (g[4] >> 31).wrapping_sub(1);
    for i in 0..5 {
        g[i] &= mask;
        h[i] = (h[i] & !mask) | g[i];
    }
    let mut f = [0u64; 4];
    let packed = (h[0] as u64)
        | ((h[1] as u64) << 26)
        | ((h[2] as u64) << 52);
    f[0] = packed & 0xffff_ffff;
    let packed2 = (packed >> 32) | ((h[2] as u64) << 20) | ((h[3] as u64) << 46);
    let _ = packed2;
    let mut full = [0u8; 16];
    let lo = (h[0] as u64) | ((h[1] as u64) << 26) | ((h[2] as u64) << 52);
    let hi = ((h[2] as u64) >> 12) | ((h[3] as u64) << 14) | ((h[4] as u64) << 40);
    let mut words = [
        (lo & 0xffff_ffff) as u32,
        ((lo >> 32) & 0xffff_ffff) as u32,
        (hi & 0xffff_ffff) as u32,
        ((hi >> 32) & 0xffff_ffff) as u32,
    ];
    let mut carry_add = 0u64;
    for i in 0..4 {
        let sum = words[i] as u64 + s[i] as u64 + carry_add;
        words[i] = sum as u32;
        carry_add = sum >> 32;
    }
    for i in 0..4 {
        full[i * 4..i * 4 + 4].copy_from_slice(&words[i].to_le_bytes());
    }
    let _ = f;
    full
}

fn pad16(len: usize) -> usize {
    (16 - (len % 16)) % 16
}

fn mac_data(aad: &[u8], ciphertext: &[u8]) -> Vec<u8> {
    let mut m = Vec::new();
    m.extend_from_slice(aad);
    m.extend(std::iter::repeat(0).take(pad16(aad.len())));
    m.extend_from_slice(ciphertext);
    m.extend(std::iter::repeat(0).take(pad16(ciphertext.len())));
    m.extend_from_slice(&(aad.len() as u64).to_le_bytes());
    m.extend_from_slice(&(ciphertext.len() as u64).to_le_bytes());
    m
}

pub fn seal(key: &[u8; 32], nonce: &[u8; 12], aad: &[u8], plaintext: &[u8]) -> Vec<u8> {
    let otk_block = chacha_block(key, 0, nonce);
    let mut poly_key = [0u8; 32];
    poly_key.copy_from_slice(&otk_block[..32]);
    let ciphertext = chacha_xor(key, nonce, 1, plaintext);
    let tag = poly1305(&mac_data(aad, &ciphertext), &poly_key);
    let mut out = ciphertext;
    out.extend_from_slice(&tag);
    out
}

pub fn open(key: &[u8; 32], nonce: &[u8; 12], aad: &[u8], sealed: &[u8]) -> Result<Vec<u8>, MlsError> {
    if sealed.len() < 16 {
        return Err(MlsError::CryptoFailure("ciphertext too short".into()));
    }
    let (ciphertext, tag) = sealed.split_at(sealed.len() - 16);
    let otk_block = chacha_block(key, 0, nonce);
    let mut poly_key = [0u8; 32];
    poly_key.copy_from_slice(&otk_block[..32]);
    let expect = poly1305(&mac_data(aad, ciphertext), &poly_key);
    if !ct_eq(&expect, tag) {
        return Err(MlsError::CryptoFailure("authentication failed".into()));
    }
    Ok(chacha_xor(key, nonce, 1, ciphertext))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn hex(bytes: &[u8]) -> String {
        bytes.iter().map(|b| format!("{:02x}", b)).collect()
    }

    #[test]
    fn rfc8439_aead_vector() {
        let mut key = [0u8; 32];
        for i in 0..32 {
            key[i] = 0x80 + i as u8;
        }
        let nonce = [0x07, 0, 0, 0, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47];
        let aad = [0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7];
        let pt = b"Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.";
        let sealed = seal(&key, &nonce, &aad, pt);
        let expect = "d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc3ff4def08e4b7a9de576d26586cec64b61161ae10b594f09e26a7e902ecbd0600691";
        assert_eq!(hex(&sealed), expect);
        let opened = open(&key, &nonce, &aad, &sealed).unwrap();
        assert_eq!(opened, pt);
        let mut bad = sealed.clone();
        bad[0] ^= 1;
        assert!(open(&key, &nonce, &aad, &bad).is_err());
    }
}
