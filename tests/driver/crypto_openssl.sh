# std.crypto against the system's OpenSSL command line (3.x / 4.x): random inputs (seeded),
# each computed by both and compared byte for byte. Skipped (status 0) without `openssl`.
#   X25519             openssl pkeyutl -derive (keys as DER), and the public key (pkey -pubout)
#   ChaCha20           openssl enc -chacha20 (IV = 32-bit counter little-endian, then the nonce)
#   Poly1305           openssl mac POLY1305
#   ChaCha20-Poly1305  built from the two commands above as RFC 8439 2.8 says (openssl's `enc`
#                      has no AEAD), compared with chacha20_poly1305_seal, opened again
#   HKDF-SHA256        openssl kdf HKDF       PBKDF2-HMAC-SHA256  openssl kdf PBKDF2
# N=<cases per primitive> (default 200); SLOW=1 also runs RFC 7748's 1,000,000-fold X25519
# iteration (minutes).
set -u
MARVIN=$1; D=$2; cd "$D" || exit 1
if ! openssl version >/dev/null 2>&1; then
  echo "SKIP: no openssl"
  exit 0
fi
cat > diff.marv <<'EOF2'
use std.os
use std.crypto
use std.rand
use std.asset

fn bytes(r: *Rng, n: i64) -> []u8 {
    b := alloc[u8](n)
    for i in 0..n {
        b[i] = u8(r.range(0, 256))
    }
    return b
}

// lengths over 0..top, every 8th next to a block edge
fn length(r: *Rng, k: i64, top: i64) -> i64 {
    if k % 8 == 7 {
        edges := []i64{0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129}
        return edges[r.range(0, len(edges))]
    }
    return r.range(0, top + 1)
}

fn put(name: str, data: []u8) {
    if !write_bytes(name, data) {
        panic(fmt("cannot write ", name))
    }
}

fn ossl(args: []str) -> (str, bool) {
    argv := vec_of([]str{"openssl"})
    argv.extend(args)
    out, st := run_capture(argv.items())
    return (out, st == 0)
}

// the hex value that `openssl mac` / `kdf` print alone on their last line
fn unhex(s: str) -> []u8 {
    ls := lines(to_lower(replace(trim(s), ":", "")))
    b, ok := hex_decode(trim(ls[len(ls) - 1]))
    return if ok { b } else { nil }
}

bad: i64

fn fail(what: str) {
    bad += 1
    if bad <= 10 {
        print("DIFFERENCE", what)
    }
}

fn main() -> i64 {
    n := parse_i64_or(args()[1], 40)
    slow := args()[2] == "1"
    r := rng(1)
    der_priv, _ := hex_decode("302e020100300506032b656e04220420")
    der_pub, _ := hex_decode("302a300506032b656e032100")
    for k in 0..n {
        sk: [32]u8
        pk: [32]u8
        copy(sk[..], bytes(&r, 32))
        copy(pk[..], bytes(&r, 32))
        if k % 3 == 0 {
            o: [32]u8
            copy(o[..], bytes(&r, 32))
            pk = x25519_public(o)
        }
        put("a.der", concat(der_priv, sk[..]))
        put("b.der", concat(der_pub, pk[..]))
        out, ok := ossl([]str{"pkeyutl", "-derive", "-inkey", "a.der", "-keyform", "DER", "-peerkey", "b.der", "-peerform", "DER"})
        mine, good := x25519(sk, pk)
        // openssl refuses an all-zero secret: so must we
        if ok != good || ok && out != mine[..] {
            fail(fmt("x25519 k=", hex_encode(sk[..]), " u=", hex_encode(pk[..])))
        }
        pub_der, okp := ossl([]str{"pkey", "-inform", "DER", "-in", "a.der", "-pubout", "-outform", "DER"})
        mp := x25519_public(sk)
        if !okp || len(pub_der) < 32 || pub_der[len(pub_der) - 32..] != mp[..] {
            fail(fmt("x25519 public key of ", hex_encode(sk[..])))
        }
    }
    for k in 0..n {
        key := bytes(&r, 32)
        nonce := bytes(&r, 12)
        ctr := u32(r.range(0, 1000))
        data := bytes(&r, length(&r, k, 300))
        put("p.bin", data)
        iv := alloc[u8](16)
        store_le32(iv, 0, ctr)
        copy(iv[4..], nonce)
        out, ok := ossl([]str{"enc", "-chacha20", "-K", hex_encode(key), "-iv", hex_encode(iv), "-in", "p.bin"})
        mine := clone(data)
        chacha20_xor(key, nonce, ctr, mine)
        if !ok || out != mine {
            fail(fmt("chacha20 len ", len(data), " counter ", ctr))
        }
    }
    for k in 0..n {
        key := bytes(&r, 32)
        if k % 5 == 0 {
            fill(key[16..], 0xFF)
        }
        data := bytes(&r, length(&r, k, 300))
        if k % 7 == 0 {
            fill(data, 0xFF)
        }
        put("p.bin", data)
        out, ok := ossl([]str{"mac", "-macopt", fmt("hexkey:", hex_encode(key)), "-in", "p.bin", "POLY1305"})
        mine := poly1305(key, data)
        if !ok || unhex(out) != mine[..] {
            fail(fmt("poly1305 len ", len(data)))
        }
    }
    for k in 0..n {
        key := bytes(&r, 32)
        nonce := bytes(&r, 12)
        ad := bytes(&r, length(&r, k + 3, 40))
        pt := bytes(&r, length(&r, k, 300))
        iv0 := alloc[u8](16)
        copy(iv0[4..], nonce)
        put("z.bin", alloc[u8](64))
        blk, ok0 := ossl([]str{"enc", "-chacha20", "-K", hex_encode(key), "-iv", hex_encode(iv0), "-in", "z.bin"})
        iv1 := clone(iv0)
        iv1[0] = 1
        put("p.bin", pt)
        ct, ok1 := ossl([]str{"enc", "-chacha20", "-K", hex_encode(key), "-iv", hex_encode(iv1), "-in", "p.bin"})
        macd := vec[u8]()
        macd.extend(ad)
        while len(macd) % 16 != 0 {
            macd.push(0)
        }
        macd.extend(ct)
        while len(macd) % 16 != 0 {
            macd.push(0)
        }
        lens := alloc[u8](16)
        store_le64(lens, 0, u64(len(ad)))
        store_le64(lens, 8, u64(len(ct)))
        macd.extend(lens)
        put("m.bin", macd.items())
        tag_hex, ok2 := ossl([]str{"mac", "-macopt", fmt("hexkey:", hex_encode(blk[..32])), "-in", "m.bin", "POLY1305"})
        tag := unhex(tag_hex)
        buf := clone(pt)
        mt: [16]u8
        chacha20_poly1305_seal(key, nonce, ad, buf, mt[..])
        if !(ok0 && ok1 && ok2) || buf != ct || mt[..] != tag {
            fail(fmt("aead seal: plaintext ", len(pt), " ad ", len(ad)))
        }
        back := clone(ct)
        if !chacha20_poly1305_open(key, nonce, ad, back, tag) || back != pt {
            fail(fmt("aead open: plaintext ", len(pt), " ad ", len(ad)))
        }
        if len(ct) > 0 {
            back2 := clone(ct)
            back2[r.range(0, len(ct))] ^= u8(1 << r.range(0, 8))
            if chacha20_poly1305_open(key, nonce, ad, back2, tag) {
                fail("aead: a flipped ciphertext bit opened")
            }
        }
    }
    for k in 0..n {
        ikm := bytes(&r, 1 + r.range(0, 100))
        salt := bytes(&r, 1 + r.range(0, 100))
        info := bytes(&r, 1 + r.range(0, 100))
        l := 1 + r.range(0, 200)
        out, ok := ossl([]str{"kdf", "-keylen", fmt(l), "-kdfopt", "digest:SHA256", "-kdfopt", fmt("hexkey:", hex_encode(ikm)), "-kdfopt", fmt("hexsalt:", hex_encode(salt)), "-kdfopt", fmt("hexinfo:", hex_encode(info)), "HKDF"})
        mine := alloc[u8](l)
        hkdf_sha256(salt, ikm, info, mine)
        if !ok || unhex(out) != mine {
            fail(fmt("hkdf ikm ", len(ikm), " salt ", len(salt), " info ", len(info), " length ", l))
        }
    }
    for k in 0..n {
        pw := bytes(&r, 1 + r.range(0, 100))
        salt := bytes(&r, 16 + r.range(0, 40))
        it := 1 + r.range(0, 1500)
        l := 1 + r.range(0, 100)
        out, ok := ossl([]str{"kdf", "-keylen", fmt(l), "-kdfopt", "digest:SHA256", "-kdfopt", fmt("hexpass:", hex_encode(pw)), "-kdfopt", fmt("hexsalt:", hex_encode(salt)), "-kdfopt", fmt("iter:", it), "PBKDF2"})
        mine := alloc[u8](l)
        pbkdf2_sha256(pw, salt, it, mine)
        if !ok || unhex(out) != mine {
            fail(fmt("pbkdf2 password ", len(pw), " salt ", len(salt), " iterations ", it, " length ", l))
        }
    }
    if slow {
        // RFC 7748 section 5.2: X25519 iterated 1,000,000 times; the last step is also asked
        // of openssl (it is the step from k = k[999999], u = k[999998])
        k: [32]u8
        k[0] = 9
        u := k
        last_k := k
        last_u := u
        for _ in 0..1000000 {
            last_k = k
            last_u = u
            x, _ := x25519(k, u)
            u = k
            k = x
        }
        if hex_encode(k[..]) != "7c3911e0ab2586fd864497297e575e6f3bc601c0883c30df5f4dd2d24f665424" {
            fail("x25519 iterated 1,000,000 times")
        }
        put("a.der", concat(der_priv, last_k[..]))
        put("b.der", concat(der_pub, last_u[..]))
        out, ok := ossl([]str{"pkeyutl", "-derive", "-inkey", "a.der", "-keyform", "DER", "-peerkey", "b.der", "-peerform", "DER"})
        if !ok || out != k[..] {
            fail("x25519: openssl disagrees on the last of 1,000,000 iterations")
        }
    }
    print(n, "cases per primitive,", bad, "differences")
    return if bad == 0 { 0 } else { 1 }
}
EOF2
"$MARVIN" build diff.marv -o diff >err 2>&1 || { cat err; echo "FAIL: build"; exit 1; }
./diff "${N:-200}" "${SLOW:-0}" || { echo "FAIL: differences with openssl"; exit 1; }
exit 0
