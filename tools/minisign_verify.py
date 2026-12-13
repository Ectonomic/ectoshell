#!/usr/bin/env python3
"""Check a minisign signature without the minisign program.

usage: minisign_verify.py PUBLIC_KEY FILE [FILE.minisig]

Exits 0 only when the signature and the signed trusted comment both check out.
Needs the Python "cryptography" package for Ed25519.
"""
import base64
import hashlib
import sys

from cryptography.exceptions import InvalidSignature
from cryptography.hazmat.primitives.asymmetric.ed25519 import Ed25519PublicKey


def main() -> int:
    if len(sys.argv) not in (3, 4):
        print(__doc__, file=sys.stderr)
        return 2
    pub_b64, path = sys.argv[1], sys.argv[2]
    sig_path = sys.argv[3] if len(sys.argv) == 4 else path + ".minisig"

    pub = base64.b64decode(pub_b64)
    if len(pub) != 42 or pub[:2] != b"Ed":
        print("not a minisign public key", file=sys.stderr)
        return 2
    key_id, key = pub[2:10], Ed25519PublicKey.from_public_bytes(pub[10:])

    lines = open(sig_path, encoding="utf-8").read().split("\n")
    sig = base64.b64decode(lines[1])
    trusted = lines[2]
    global_sig = base64.b64decode(lines[3])
    if len(sig) != 74 or not trusted.startswith("trusted comment: "):
        print("not a minisign signature file", file=sys.stderr)
        return 2
    alg, sig_key_id, signature = sig[:2], sig[2:10], sig[10:]
    if sig_key_id != key_id:
        print("signature was made with a different key", file=sys.stderr)
        return 1

    if alg == b"ED":  # the file is hashed first
        h = hashlib.blake2b(digest_size=64)
        with open(path, "rb") as f:
            for chunk in iter(lambda: f.read(1 << 20), b""):
                h.update(chunk)
        message = h.digest()
    elif alg == b"Ed":  # legacy: the file itself is signed
        message = open(path, "rb").read()
    else:
        print("unknown signature algorithm", file=sys.stderr)
        return 2

    try:
        key.verify(signature, message)
        key.verify(global_sig, signature + trusted[len("trusted comment: "):].encode())
    except InvalidSignature:
        print(f"BAD signature: {path}", file=sys.stderr)
        return 1
    print(f"good signature: {path} ({trusted})")
    return 0


if __name__ == "__main__":
    sys.exit(main())
