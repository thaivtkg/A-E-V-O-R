import sqlite3, threading, hashlib, secrets, time


class Store:
    def __init__(self, path):
        self.db = sqlite3.connect(path, check_same_thread=False, isolation_level=None)
        self.lock = threading.RLock()
        self.db.executescript("""
    CREATE TABLE IF NOT EXISTS devices(id TEXT PRIMARY KEY,name TEXT, digest TEXT UNIQUE);
    CREATE TABLE IF NOT EXISTS settings(k TEXT PRIMARY KEY,v TEXT);
    """)
        self.code = None

    def get(self, k, default=""):
        with self.lock:
            return (
                self.db.execute("SELECT v FROM settings WHERE k=?", (k,)).fetchone()
                or [default]
            )[0]

    def set(self, k, v):
        with self.lock:
            self.db.execute("REPLACE INTO settings VALUES(?,?)", (k, v))

    def issue(self):
        with self.lock:
            self.code = secrets.token_urlsafe(32)
            self.until = time.monotonic() + 120
            return self.code

    def pair(self, code, name):
        with self.lock:
            if (
                not self.code
                or self.until < time.monotonic()
                or not secrets.compare_digest(code.encode(), self.code.encode())
            ):
                return None
            self.code = None
            t = secrets.token_urlsafe(32)
            self.db.execute(
                "INSERT INTO devices VALUES(?,?,?)",
                (secrets.token_hex(12), name, digest(t)),
            )
            return t

    def lookup(self, t):
        with self.lock:
            return self.db.execute(
                "SELECT id FROM devices WHERE digest=?", (digest(t),)
            ).fetchone()

    def devices(self):
        with self.lock:
            return [
                dict(id=i, name=n)
                for i, n in self.db.execute("SELECT id,name FROM devices")
            ]

    def revoke(self, i):
        with self.lock:
            self.db.execute("DELETE FROM devices WHERE id=?", (i,))

    def rotate(self, t):
        with self.lock:
            new = secrets.token_urlsafe(32)
            if self.db.execute(
                "UPDATE devices SET digest=? WHERE digest=?", (digest(new), digest(t))
            ).rowcount:
                return new


def digest(t):
    return hashlib.sha256(t.encode()).hexdigest()
