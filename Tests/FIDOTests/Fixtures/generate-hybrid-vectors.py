"""Independent caBLE KNpsk0 fixtures, using Python cryptography, not Broder code.
Run: python3 -m pip install cryptography; python3 generate-hybrid-vectors.py
Reference: Chromium 23fe46e5561336adbfeb0948f99bcd9d8af22e41
  device/fido/cable/{noise.cc,v2_handshake.cc,v2_constants.h}
Fixed keys are test-only. Requires cryptography only to regenerate this file.
"""
import hashlib
import hmac
import json
from pathlib import Path
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from cryptography.hazmat.primitives.kdf.hkdf import HKDF


def hkdf(ikm, salt=b'', info=b'', size=32):
    return HKDF(algorithm=hashes.SHA256(), length=size, salt=salt, info=info).derive(ikm)


def cbor(value):
    def head(major, n):
        if n < 24:
            return bytes([major * 32 + n])
        size = 1 if n < 256 else 2 if n < 65536 else 4
        return bytes([major * 32 + {1: 24, 2: 25, 4: 26}[size]]) + n.to_bytes(size, 'big')
    if isinstance(value, bool):
        return bytes([245 if value else 244])
    if isinstance(value, int):
        return head(0, value) if value >= 0 else head(1, -1-value)
    if isinstance(value, bytes):
        return head(2, len(value)) + value
    if isinstance(value, str):
        return head(3, len(value.encode())) + value.encode()
    if isinstance(value, list):
        return head(4, len(value)) + b''.join(map(cbor, value))
    pairs = sorted((cbor(k), cbor(v)) for k, v in value.items())
    pairs.sort(key=lambda x: (len(x[0]), x[0]))
    return head(5, len(pairs)) + b''.join(k + v for k, v in pairs)


def point(key, compressed=False):
    return key.public_key().public_bytes(serialization.Encoding.X962,
        serialization.PublicFormat.CompressedPoint if compressed else serialization.PublicFormat.UncompressedPoint)


secret = bytes(range(16))
advert_key = hkdf(secret, info=(1).to_bytes(4, 'little'), size=64)
tunnel_id = hkdf(secret, info=(2).to_bytes(4, 'little'), size=16)
advert_plain = bytes([0]) + bytes(range(0x10, 0x1a)) + bytes.fromhex('aabbcc0100')
ecb = Cipher(algorithms.AES(advert_key[:32]), modes.ECB()).encryptor()
advert_ct = ecb.update(advert_plain) + ecb.finalize()
advert = advert_ct + hmac.digest(advert_key[32:], advert_ct, 'sha256')[:4]
psk = hkdf(secret, salt=advert_plain, info=(3).to_bytes(4, 'little'))
static, client, server = (ec.derive_private_key(i, ec.SECP256R1()) for i in (1, 2, 3))
qr_bytes = cbor({0: point(static, True), 1: secret, 2: 2, 3: 1700000000, 4: False, 5: 'ga'})
widths = [0, 3, 5, 8, 10, 13, 15, 17]
qr = 'FIDO:/' + ''.join(str(int.from_bytes(c, 'little')).zfill(widths[len(c)])
    for c in (qr_bytes[i:i+7] for i in range(0, len(qr_bytes), 7)))
ck = b'Noise_KNpsk0_P256_AESGCM_SHA256'.ljust(32, b'\0')
h = ck

def mix_hash(data):
    global h
    h = hashlib.sha256(h + data).digest()

def mix_key(data):
    global ck, key
    derived = hkdf(data, salt=ck, size=64)
    ck, key = derived[:32], derived[32:]

mix_hash(b'\1')
mix_hash(point(static))
derived = hkdf(psk, salt=ck, size=96)
ck, key = derived[:32], derived[64:]
mix_hash(derived[32:64])
mix_hash(point(client))
mix_key(point(client))
tag = AESGCM(key).encrypt(bytes(12), b'', h)
initial = point(client) + tag
mix_hash(tag)
mix_hash(point(server))
mix_key(point(server))
mix_key(server.exchange(ec.ECDH(), client.public_key()))
mix_key(server.exchange(ec.ECDH(), static.public_key()))
tag = AESGCM(key).encrypt(bytes(12), b'', h)
response = point(server) + tag
mix_hash(tag)
traffic = hkdf(b'', salt=ck, size=64)
write, read = traffic[:32], traffic[32:]


def frame(data, key, counter):
    padding = 31 - len(data) % 32
    return AESGCM(key).encrypt(bytes(8) + counter.to_bytes(4, 'big'), data + bytes(padding) + bytes([padding]), b'')

info = cbor({1: ['FIDO_2_0', 'FIDO_2_1'], 2: ['prf', 'largeBlob'], 3: bytes(16),
             4: {'rk': True, 'uv': True}, 5: 4096, 10: [{'type': 'public-key', 'alg': -7}]})
post = cbor({1: info, 3: ['ctap']})
command = bytes.fromhex('02a2016b6578616d706c652e636f6d025820') + bytes(32)
reply = bytes.fromhex('0100a101a26269644301020364747970656a7075626c69632d6b6579')
update = b'\2' + cbor({1: 'ignored linking data'})
values = dict(secret=secret, advertKey=advert_key, tunnelID=tunnel_id, advertPlain=advert_plain,
              advert=advert, psk=psk, qrCBOR=qr_bytes, initial=initial, response=response,
              writeKey=write, readKey=read, handshakeHash=h, info=info, post=post,
              encryptedPost=frame(post, read, 0), command=command,
              encryptedCommand=frame(b'\1' + command, write, 0),
              reply=reply, encryptedUpdate=frame(update, read, 1), encryptedReply=frame(reply, read, 2),
              encryptedShutdown=frame(b'\0', write, 1),
              legacyPost=frame(post + bytes(4) + bytes([4, 0]), read, 0),
              legacyReply=frame(reply[1:], read, 1), legacyCommand=frame(command, write, 0))
output = {k: v.hex() for k, v in values.items()}
output['qr'] = qr
Path(__file__).with_name('hybrid-vectors.json').write_text(json.dumps(output, indent=2) + '\n')
