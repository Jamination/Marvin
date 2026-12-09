# std.crypto

`use std.crypto`. Pure-Marvin SHA-256, HMAC-SHA256 (also with a precomputed key), HKDF-SHA256,
PBKDF2-HMAC-SHA256, X25519, ChaCha20, Poly1305 and the ChaCha20-Poly1305 AEAD (RFC 8439),
constant-time comparison, `secure_wipe`, Hex and Base64 / Base64URL codecs, and
operating-system cryptographic random bytes. Static and libc-free on Linux.

What is enough for an encrypted, authenticated channel (a Noise or TLS-like handshake: X25519
for the key exchange, HKDF for the keys, ChaCha20-Poly1305 for the records) and for storing
passwords (PBKDF2). Not here: signatures (Ed25519), RSA, AES, TLS itself.

## SHA-256 & HMAC-SHA256

| Declaration | Description |
|---|---|
| `sha256(data: []u8) -> [32]u8` | 32-byte SHA-256 digest (FIPS 180-4). |
| `sha256_hex(data: []u8) -> str` | Lowercase 64-character hex SHA-256 digest. |
| `sha256_new() -> Sha256` | Starts an incremental SHA-256 hasher. |
| `sha256_update(s: *Sha256, data: []u8)` | Feeds more bytes into `s`. |
| `sha256_final(s: *Sha256) -> [32]u8` | Finalizes `s` and returns its 32-byte digest. |
| `hmac_sha256(key: []u8, msg: []u8) -> [32]u8` | 32-byte HMAC-SHA256 (RFC 2104). |
| `hmac_sha256_hex(key: []u8, msg: []u8) -> str` | Lowercase hex HMAC-SHA256. |
| `hmac_sha256_key(key: []u8) -> HmacKey` | The key's two padded blocks hashed once: for many messages under one key, each costs two SHA-256 blocks less (PBKDF2 and HKDF use it). |
| `hmac_sha256_with(k: *HmacKey, msg: []u8) -> [32]u8` | HMAC-SHA256 of `msg` under the precomputed key: the same as `hmac_sha256(key, msg)`. |
| `hmac_sha256_new(k: *HmacKey) -> HmacSha256` | Starts an HMAC of a message given in pieces. |
| `hmac_sha256_update(h: *HmacSha256, data: []u8)` | Feeds more bytes. |
| `hmac_sha256_final(h: *HmacSha256) -> [32]u8` | The HMAC of everything fed to `h`. |

## Key derivation

| Declaration | Description |
|---|---|
| `hkdf_sha256_extract(salt: []u8, ikm: []u8) -> [32]u8` | HKDF-Extract (RFC 5869): the pseudorandom key. An empty salt means 32 zero bytes. |
| `hkdf_sha256_expand(prk: []u8, info: []u8, out: []u8) -> bool` | HKDF-Expand into `out` (at most 255 × 32 = 8160 bytes; `false` and nothing written if longer). |
| `hkdf_sha256(salt: []u8, ikm: []u8, info: []u8, out: []u8) -> bool` | Extract, then expand. |
| `pbkdf2_sha256(password: []u8, salt: []u8, iterations: i64, out: []u8)` | PBKDF2-HMAC-SHA256 (RFC 8018 section 5.2) into `out`; `iterations` >= 1 (else an assertion failure). Two SHA-256 blocks per iteration. |

## X25519 (RFC 7748)

| Declaration | Description |
|---|---|
| `x25519(private: [32]u8, public: [32]u8) -> ([32]u8, bool)` | The shared secret of our private key and their public key (the private key clamped, the public key's top bit ignored). `false` when it is all zeros: their key is of small order and the "secret" is known to anyone; refuse the exchange then (RFC 7748 section 6.1; Noise requires it). |
| `x25519_public(private: [32]u8) -> [32]u8` | The public key (X25519 with the base point 9). |
| `x25519_keygen() -> ([32]u8, bool)` | A new private key from `random_bytes` (`false`: no random numbers). |

A field element is 5 limbs of 51 bits; products are 128-bit sums of `mul_wide` and `addc`.
About 0.15 ms per call on a current x86-64 core.

## ChaCha20, Poly1305 and the AEAD (RFC 8439)

| Declaration | Description |
|---|---|
| `chacha20_xor(key: []u8, nonce: []u8, counter: u32, data: []u8)` | XORs the key stream of a 32-byte key and a 12-byte nonce, from block `counter` on, into `data`: encrypts or decrypts it in place. One key and nonce cover 2^32 blocks of 64 bytes. |
| `poly1305(key: []u8, msg: []u8) -> [16]u8` | The Poly1305 tag of `msg` under a 32-byte one-time key (never two messages under one key). |
| `poly1305_new(key: []u8) -> Poly1305`, `poly1305_update(p: *Poly1305, data: []u8)`, `poly1305_final(p: *Poly1305) -> [16]u8` | The same, given in pieces (`final` wipes `p`). |
| `chacha20_poly1305_seal(key: []u8, nonce: []u8, ad: []u8, buf: []u8, tag: []u8)` | Encrypts `buf` in place and writes the 16-byte tag over `ad` (sent in clear, may be empty) and the ciphertext into `tag`. Never use a nonce twice with one key (a counter is the usual nonce). |
| `chacha20_poly1305_open(key: []u8, nonce: []u8, ad: []u8, buf: []u8, tag: []u8) -> bool` | Checks the tag first (compared in constant time) and decrypts `buf` in place only if it is right. `false`, `buf` unchanged: anything was changed, or the key, nonce or `ad` differ, or `tag` is not 16 bytes. |
| `chacha20_poly1305_encrypt(key, nonce, ad, plain: []u8) -> []u8` | The ciphertext followed by the tag, in new memory. |
| `chacha20_poly1305_decrypt(key, nonce, ad, sealed: []u8) -> ([]u8, bool)` | The plaintext in new memory; `(nil, false)` if `sealed` is shorter than a tag or does not verify. |

A key that is not 32 bytes or a nonce that is not 12 is an assertion failure.

## Constant time and wiping

| Declaration | Description |
|---|---|
| `const_time_eq(a: []u8, b: []u8) -> bool` | Equality of two byte slices in a time that depends only on their length (`false` at once if the lengths differ: lengths are public). For tags, MACs and password hashes: `==` stops at the first difference and tells an attacker how many bytes were right. |
| `secure_wipe(s: []u8)` | Overwrites `s` with zeros, always: for keys and other secrets before their memory is released or reused. |

- **No secret-dependent branch or table index** anywhere in this module: the X25519 ladder
  swaps with masks, the field and Poly1305 arithmetic carry with shifts and masks, final
  reductions select with masks, tags are compared by `const_time_eq`. (Lengths, counts and
  which function is called are not secret.)
- **This survives optimisation.** The compiler does not turn arithmetic into branches: a mask,
  `addc` and a comparison used as a number (`u64(a < b)`) become `and`, `add`, `setc`, never a
  jump. `const_time_eq` is never inlined; its loop ORs the XOR of every byte pair into one
  accumulator (vectorised, 32 bytes a step) and may end only on the length: every conditional
  jump in it follows a compare of a length or an index. `secure_wipe` is never inlined, writes
  through its parameter (memory the caller can still read, so no optimisation may drop the
  stores) and ends with a fence. `tests/driver/crypto_codegen.sh` reads the generated machine
  code and fails if any of this stops being true; a plain `fill(key[..], 0)` of a local that
  is not read again may be removed by the optimiser, `secure_wipe` may not.
- The functions above wipe their own temporary copies of keys and key streams (on the stack).
  Copies the program makes (a `[32]u8` passed by value is a copy) are the program's to wipe.
- Not claimed: protection against attackers on the same machine who measure caches, power or
  speculative execution beyond what having no secret-dependent branches and indices gives.

## Tests

`tests/std/crypto_aead.marv`: the vectors of RFC 7748 (X25519, the small-order keys refused;
iterated 1,000 times: `tests/std/crypto_x25519_iter.marv`), RFC 8439 (ChaCha20, Poly1305
including the edge cases of A.3, the AEAD), RFC 5869 (HKDF) and the published
PBKDF2-HMAC-SHA256 vectors (RFC 7914 section 11 and those for RFC 6070's inputs), with
tampering at every place. `tests/driver/crypto_openssl.sh` compares random inputs with the
system's `openssl` command (skipped without it); `N=2000 SLOW=1` also runs RFC 7748's
1,000,000-fold iteration (minutes), its last step checked by `openssl` too.

## Hex & Base64

| Declaration | Description |
|---|---|
| `hex_encode(data: []u8) -> str` | Lowercase hexadecimal encoding of bytes. |
| `hex_decode(s: str) -> ([]u8, bool)` | Decodes even-length upper/lower hex; `(nil, false)` on bad input. |
| `base64_encode(data: []u8) -> str` | Standard Base64 (RFC 4648) with `=` padding. |
| `base64_decode(s: str) -> ([]u8, bool)` | Decodes standard Base64 (with or without `=`). |
| `base64url_encode(data: []u8) -> str` | URL-safe Base64 (`-`, `_`) without padding. |
| `base64url_decode(s: str) -> ([]u8, bool)` | Decodes URL-safe Base64 (with or without `=`). |

## Cryptographic randomness

| Declaration | Description |
|---|---|
| `random_bytes(out: []u8) -> bool` | Fills `out` from the OS CSPRNG (`getrandom` on Linux x86-64/arm64, `RtlGenRandom` on Windows, `arc4random_buf` on macOS). |
| `random_u64() -> (u64, bool)` | Returns a cryptographically random `u64`. |
