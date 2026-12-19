from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization as s
from cryptography.hazmat.primitives.asymmetric import ec
import datetime as dt, secrets, win32crypt


def identity(root):
    cert = root / "server.pem"
    key = root / "key.pem"
    password = root / "protected.bin"
    if not cert.exists():
        pw = secrets.token_bytes(32).hex().encode()
        password.write_bytes(
            win32crypt.CryptProtectData(pw, "Aevor", None, None, None, 1)
        )
        private = ec.generate_private_key(ec.SECP256R1())
        key.write_bytes(
            private.private_bytes(
                s.Encoding.PEM, s.PrivateFormat.PKCS8, s.BestAvailableEncryption(pw)
            )
        )
        now = dt.datetime.now(dt.timezone.utc)
        name = x509.Name([x509.NameAttribute(x509.NameOID.COMMON_NAME, "Aevor")])
        x = (
            x509.CertificateBuilder()
            .issuer_name(name)
            .subject_name(name)
            .public_key(private.public_key())
            .serial_number(x509.random_serial_number())
            .not_valid_before(now - dt.timedelta(days=1))
            .not_valid_after(now + dt.timedelta(days=3650))
            .add_extension(
                x509.BasicConstraints(ca=False, path_length=None), critical=True
            )
            .sign(private, hashes.SHA256())
        )
        cert.write_bytes(x.public_bytes(s.Encoding.PEM))
    fp = (
        x509.load_pem_x509_certificate(cert.read_bytes())
        .fingerprint(hashes.SHA256())
        .hex()
    )
    return fp, dict(
        ssl_certfile=str(cert),
        ssl_keyfile=str(key),
        ssl_keyfile_password=win32crypt.CryptUnprotectData(
            password.read_bytes(), None, None, None, 1
        )[1].decode(),
    )
