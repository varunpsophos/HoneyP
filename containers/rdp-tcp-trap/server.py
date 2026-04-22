#!/usr/bin/env python3
"""Minimal TCP listener on RDP port — logs connection attempts (not a full RDP stack)."""
import logging
import os
import socket
import threading

LISTEN_HOST = os.environ.get("TRAP_BIND", "0.0.0.0")
LISTEN_PORT = int(os.environ.get("TRAP_PORT", "3389"))

logging.basicConfig(
    level=logging.INFO,
    format="%(asctime)s [RDP_TRAP] %(message)s",
)


def handle_client(conn: socket.socket, addr):
    logging.info("CONNECT peer=%s:%s", addr[0], addr[1])
    try:
        conn.settimeout(5.0)
        conn.recv(65536)
    except OSError:
        pass
    finally:
        try:
            conn.close()
        except OSError:
            pass


def main():
    s = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
    s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
    s.bind((LISTEN_HOST, LISTEN_PORT))
    s.listen(256)
    logging.info("Listening on %s:%s", LISTEN_HOST, LISTEN_PORT)
    while True:
        c, a = s.accept()
        threading.Thread(target=handle_client, args=(c, a), daemon=True).start()


if __name__ == "__main__":
    main()
