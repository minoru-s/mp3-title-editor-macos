#!/usr/bin/env python3
import struct
import sys
from pathlib import Path


def main() -> None:
    if len(sys.argv) < 4 or len(sys.argv[2:]) % 2:
        raise SystemExit("usage: make_icns.py OUTPUT TYPE PNG [TYPE PNG ...]")

    chunks = []
    for chunk_type, png_path in zip(sys.argv[2::2], sys.argv[3::2]):
        if len(chunk_type) != 4:
            raise SystemExit(f"invalid chunk type: {chunk_type}")
        payload = Path(png_path).read_bytes()
        chunks.append(chunk_type.encode("ascii") + struct.pack(">I", len(payload) + 8) + payload)

    body = b"".join(chunks)
    Path(sys.argv[1]).write_bytes(b"icns" + struct.pack(">I", len(body) + 8) + body)


if __name__ == "__main__":
    main()
