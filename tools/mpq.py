"""Just enough MPQ to read two files out of the client and write one archive.

This is not a general MPQ library. It reads what a 3.3.5a locale archive
actually contains -- zlib-compressed sectors -- and writes the one shape the
client needs from us: a small archive of stored-uncompressed files. Anything
outside that raises rather than guessing.

Written so the installer has no third-party dependencies -- MPQ tooling is
where an install stops being a download and starts being a project.

Format reference: the MPQ header, the encrypted hash and block tables, and
the Blizzard hashing/encryption routines are as described by StormLib.
"""

import struct
import zlib

MAGIC = b"MPQ\x1a"

FLAG_IMPLODE = 0x00000100
FLAG_COMPRESS = 0x00000200
FLAG_ENCRYPTED = 0x00010000
FLAG_FIX_KEY = 0x00020000
FLAG_PATCH_FILE = 0x00100000
FLAG_SINGLE_UNIT = 0x01000000
FLAG_DELETED = 0x02000000
FLAG_SECTOR_CRC = 0x04000000
FLAG_EXISTS = 0x80000000

HASH_TABLE_OFFSET, HASH_NAME_A, HASH_NAME_B, HASH_FILE_KEY = 0, 1, 2, 3

_MASK = 0xFFFFFFFF


def _build_crypt_table():
    table = [0] * 0x500
    seed = 0x00100001
    for i in range(0x100):
        index = i
        for _ in range(5):
            seed = (seed * 125 + 3) % 0x2AAAAB
            a = (seed & 0xFFFF) << 16
            seed = (seed * 125 + 3) % 0x2AAAAB
            b = seed & 0xFFFF
            table[index] = a | b
            index += 0x100
    return table


CRYPT = _build_crypt_table()


def normalize(name):
    """MPQ paths are backslash-separated and case-insensitive."""
    return name.replace("/", "\\")


def hash_string(text, hash_type):
    seed1, seed2 = 0x7FED7FED, 0xEEEEEEEE
    for char in normalize(text).upper():
        value = ord(char)
        seed1 = (CRYPT[(hash_type << 8) + value] ^ (seed1 + seed2)) & _MASK
        seed2 = (value + seed1 + seed2 + (seed2 << 5) + 3) & _MASK
    return seed1


def decrypt(data, key):
    seed = 0xEEEEEEEE
    out = bytearray()
    for offset in range(0, len(data) - len(data) % 4, 4):
        seed = (seed + CRYPT[0x400 + (key & 0xFF)]) & _MASK
        value = struct.unpack_from("<I", data, offset)[0]
        value = (value ^ (key + seed)) & _MASK
        key = (((~key << 0x15) + 0x11111111) | (key >> 0x0B)) & _MASK
        seed = (value + seed + (seed << 5) + 3) & _MASK
        out += struct.pack("<I", value)
    out += data[len(out):]          # trailing bytes are left as they are
    return bytes(out)


def encrypt(data, key):
    seed = 0xEEEEEEEE
    out = bytearray()
    for offset in range(0, len(data) - len(data) % 4, 4):
        seed = (seed + CRYPT[0x400 + (key & 0xFF)]) & _MASK
        value = struct.unpack_from("<I", data, offset)[0]
        out += struct.pack("<I", (value ^ (key + seed)) & _MASK)
        key = (((~key << 0x15) + 0x11111111) | (key >> 0x0B)) & _MASK
        seed = (value + seed + (seed << 5) + 3) & _MASK
    out += data[len(out):]
    return bytes(out)


class MPQError(Exception):
    pass


# --------------------------------------------------------------------------
# Decompression

def _decompress(data, expected):
    """One sector: a mask byte saying how it was packed, then the payload.

    Every file in a 3.3.5a locale archive is zlib -- checked across
    locale-enUS, base-enUS and the patch-enUS chain, 17,000-odd entries, all
    flagged 0x84000200. The other methods MPQ allows (PKWARE implode, bzip2,
    LZMA, the audio codecs) are reported rather than guessed at.
    """
    mask, payload = data[0], data[1:]
    if mask == 0x02:
        return zlib.decompress(payload)
    raise MPQError("sector uses compression 0x%02X, which this reader does "
                   "not implement" % mask)


# --------------------------------------------------------------------------
# Reading

class Archive(object):
    """An MPQ opened for reading."""

    def __init__(self, path):
        self.path = path
        with open(path, "rb") as handle:
            self.data = handle.read()
        self._read_header()
        self._read_tables()

    def _read_header(self):
        # Archives can sit behind other data; the header is aligned to 512.
        offset = 0
        while offset + 4 <= len(self.data):
            if self.data[offset:offset + 4] == MAGIC:
                break
            offset += 512
        else:
            raise MPQError("%s is not an MPQ archive" % self.path)
        self.base = offset
        (_, _, _, self.version, self.sector_shift, hash_pos, block_pos,
         self.hash_count, self.block_count) = struct.unpack_from(
            "<4sIIHHIIII", self.data, offset)
        self.sector_size = 512 << self.sector_shift
        self.hash_pos = self.base + hash_pos
        self.block_pos = self.base + block_pos

    def _read_tables(self):
        raw = self.data[self.hash_pos:self.hash_pos + self.hash_count * 16]
        self.hash_table = decrypt(raw, hash_string("(hash table)", HASH_FILE_KEY))
        raw = self.data[self.block_pos:self.block_pos + self.block_count * 16]
        self.block_table = decrypt(raw, hash_string("(block table)", HASH_FILE_KEY))

    def _find(self, name):
        start = hash_string(name, HASH_TABLE_OFFSET) % self.hash_count
        want_a = hash_string(name, HASH_NAME_A)
        want_b = hash_string(name, HASH_NAME_B)
        for step in range(self.hash_count):
            entry = (start + step) % self.hash_count
            a, b, locale, _, block = struct.unpack_from(
                "<IIHHI", self.hash_table, entry * 16)
            if block == 0xFFFFFFFF:            # empty, never used: stop
                return None
            if a == want_a and b == want_b and block != 0xFFFFFFFE:
                return block
        return None

    def __contains__(self, name):
        return self._find(name) is not None

    def read(self, name):
        """Return the contents of one file, or raise KeyError."""
        block = self._find(name)
        if block is None:
            raise KeyError(name)
        offset, packed_size, size, flags = struct.unpack_from(
            "<IIII", self.block_table, block * 16)
        if not flags & FLAG_EXISTS or flags & FLAG_DELETED:
            raise KeyError(name)
        if flags & FLAG_PATCH_FILE:
            raise MPQError("%s is an incremental patch file" % name)
        start = self.base + offset
        raw = self.data[start:start + packed_size]

        key = None
        if flags & FLAG_ENCRYPTED:
            key = hash_string(name.split("\\")[-1], HASH_FILE_KEY)
            if flags & FLAG_FIX_KEY:
                key = ((key + offset) ^ size) & _MASK

        compressed = flags & (FLAG_COMPRESS | FLAG_IMPLODE)
        if flags & FLAG_SINGLE_UNIT:
            if key is not None:
                raw = decrypt(raw, key)
            if not compressed or packed_size == size:
                return raw[:size]
            return _decompress(raw, size)

        sector_size = self.sector_size
        sector_count = (size + sector_size - 1) // sector_size
        if not compressed:
            if key is not None:
                out = bytearray()
                for index in range(sector_count):
                    chunk = raw[index * sector_size:(index + 1) * sector_size]
                    out += decrypt(chunk, (key + index) & _MASK)
                return bytes(out[:size])
            return raw[:size]

        table_length = (sector_count + 1) * 4
        if flags & FLAG_SECTOR_CRC:
            table_length += 4
        table = raw[:table_length]
        if key is not None:
            table = decrypt(table, (key - 1) & _MASK)
        offsets = struct.unpack_from("<%dI" % (sector_count + 1), table)

        out = bytearray()
        for index in range(sector_count):
            chunk = raw[offsets[index]:offsets[index + 1]]
            if key is not None:
                chunk = decrypt(chunk, (key + index) & _MASK)
            want = min(sector_size, size - len(out))
            if len(chunk) == want:                 # stored as-is
                out += chunk
            else:
                out += _decompress(chunk, want)
        return bytes(out[:size])


# --------------------------------------------------------------------------
# Writing

def _table_size(file_count):
    size = 16
    while size < file_count * 2:
        size *= 2
    return size


def write(path, files, sector_shift=3):
    """Create an archive containing `files` -- {internal path: bytes}.

    Everything is stored uncompressed and unencrypted. These are a handful of
    small Lua files; compressing them would buy nothing and add a second thing
    that has to be exactly right for the client to boot.

    The header is format version 2, matching both Blizzard's own 3.3.5a locale
    archives and the archive this project shipped before -- known to load.
    """
    entries = [(normalize(name), data) for name, data in files.items()]
    listing = "\r\n".join(name for name, _ in entries) + "\r\n"
    entries.append(("(listfile)", listing.encode("ascii")))

    header_size = 44
    hash_count = _table_size(len(entries))

    blob = bytearray()
    blocks = []
    for _, data in entries:
        blocks.append((header_size + len(blob), len(data), len(data),
                       FLAG_EXISTS))
        blob += data

    hash_table = bytearray(b"\xFF" * (hash_count * 16))
    for index, (name, _) in enumerate(entries):
        slot = hash_string(name, HASH_TABLE_OFFSET) % hash_count
        while struct.unpack_from("<I", hash_table, slot * 16 + 12)[0] != 0xFFFFFFFF:
            slot = (slot + 1) % hash_count
        struct.pack_into("<IIHHI", hash_table, slot * 16,
                         hash_string(name, HASH_NAME_A),
                         hash_string(name, HASH_NAME_B),
                         0, 0, index)

    block_table = bytearray()
    for offset, packed, size, flags in blocks:
        block_table += struct.pack("<IIII", offset, packed, size, flags)

    hash_pos = header_size + len(blob)
    block_pos = hash_pos + len(hash_table)
    archive_size = block_pos + len(block_table)

    # v2 adds a 64-bit block table offset and the high halves of the table
    # positions; all zero here, since nothing this writes is anywhere near 4 GB.
    header = struct.pack("<4sIIHHIIII", MAGIC, header_size, archive_size,
                         1, sector_shift, hash_pos, block_pos,
                         hash_count, len(blocks))
    header += struct.pack("<QHH", 0, 0, 0)

    with open(path, "wb") as handle:
        handle.write(header)
        handle.write(blob)
        handle.write(encrypt(bytes(hash_table),
                             hash_string("(hash table)", HASH_FILE_KEY)))
        handle.write(encrypt(bytes(block_table),
                             hash_string("(block table)", HASH_FILE_KEY)))
    return archive_size
