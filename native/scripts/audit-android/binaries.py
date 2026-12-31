# @ai-generated
"""Pure-Python readers of ELF libraries, the 16 KB offsets of an APK and DEX files."""

from __future__ import annotations

import dataclasses
import struct
import zipfile
from pathlib import Path

from constants import ABI_ELF_CLASS, ABI_ELF_MACHINE, PAGE_SIZE_16KB
from tools import run_tool

# ---------------------------------------------------------------------------
# Pure-Python Binary Parsers: ELF, 16 KB APK ZIP, DEX, AXML, AAB Protobuf
# ---------------------------------------------------------------------------

@dataclasses.dataclass
class ElfLoadReport:
    valid: bool
    error: str | None = None
    e_machine: int = 0
    load_aligns: list[int] = dataclasses.field(default_factory=list)


def inspect_elf_load_segments(data: bytes, expected_abi: str | None = None) -> ElfLoadReport:
    # @ai-start
    if len(data) < 64 or data[:4] != b"\x7fELF":
        return ElfLoadReport(False, "Not a valid ELF binary (bad magic or truncated header)")
    elf_class = data[4]
    if elf_class not in (1, 2):
        return ElfLoadReport(False, f"Unknown ELF class (EI_CLASS={elf_class})")
    if expected_abi in ABI_ELF_CLASS and elf_class != ABI_ELF_CLASS[expected_abi]:
        return ElfLoadReport(
            False,
            f"ELF class mismatch for ABI {expected_abi}: expected {ABI_ELF_CLASS[expected_abi]}, got {elf_class}",
        )
    # @ai-end
    if data[5] != 1:
        return ElfLoadReport(False, f"Expected little-endian ELF (EI_DATA=1), got {data[5]}")

    (e_machine,) = struct.unpack_from("<H", data, 18)
    if expected_abi in ABI_ELF_MACHINE and e_machine != ABI_ELF_MACHINE[expected_abi]:
        return ElfLoadReport(
            False,
            f"ELF machine mismatch for ABI {expected_abi}: expected {ABI_ELF_MACHINE[expected_abi]}, got {e_machine}",
            e_machine=e_machine,
        )

    # @ai-start
    is64 = elf_class == 2
    (e_phoff,) = struct.unpack_from("<Q" if is64 else "<I", data, 32 if is64 else 28)
    e_phentsize, e_phnum = struct.unpack_from("<HH", data, 54 if is64 else 42)
    if e_phnum == 0 or e_phentsize < (56 if is64 else 32):
    # @ai-end
        return ElfLoadReport(
            False,
            f"Invalid program header table (e_phnum={e_phnum}, e_phentsize={e_phentsize})",
            e_machine=e_machine,
        )
    if e_phoff + e_phnum * e_phentsize > len(data):
        return ElfLoadReport(False, "Truncated ELF program header table", e_machine=e_machine)

    load_aligns: list[int] = []
    misaligned: list[str] = []
    for idx in range(e_phnum):
        off = e_phoff + idx * e_phentsize
        # @ai-start
        if is64:
            p_type, _p_flags, p_offset, p_vaddr, _p_paddr, _p_filesz, _p_memsz, p_align = (
                struct.unpack_from("<IIQQQQQQ", data, off)
            )
        else:
            p_type, p_offset, p_vaddr, _p_paddr, _p_filesz, _p_memsz, _p_flags, p_align = (
                struct.unpack_from("<IIIIIIII", data, off)
            )
        # @ai-end
        if p_type == 1:  # PT_LOAD
            load_aligns.append(p_align)
            if (p_offset % PAGE_SIZE_16KB) != (p_vaddr % PAGE_SIZE_16KB):
                misaligned.append(f"PT_LOAD[{idx}](off=0x{p_offset:x}, vaddr=0x{p_vaddr:x})")

    if not load_aligns:
        return ElfLoadReport(False, "Zero PT_LOAD segments found in ELF", e_machine=e_machine)

    bad_aligns = [a for a in load_aligns if a < PAGE_SIZE_16KB or (a & (a - 1)) != 0]
    if bad_aligns:
        return ElfLoadReport(
            False,
            f"Non-16KB PT_LOAD alignment(s): {', '.join(hex(a) for a in bad_aligns)} (required power-of-two >= 0x4000)",
            e_machine=e_machine,
            load_aligns=load_aligns,
        )
    if misaligned:
        return ElfLoadReport(
            False,
            f"16 KB p_offset/p_vaddr congruence violation: {', '.join(misaligned)}",
            e_machine=e_machine,
            load_aligns=load_aligns,
        )
    return ElfLoadReport(True, None, e_machine=e_machine, load_aligns=load_aligns)


def check_readelf_16kb(readelf_bin: str, so_path: Path) -> tuple[bool, str]:
    rc, out, err = run_tool([readelf_bin, "-lW", str(so_path)])
    if rc != 0:
        return False, f"readelf failed (rc={rc}): {err.strip()}"
    aligns: list[int] = []
    for line in out.splitlines():
        cols = line.split()
        if cols and cols[0] == "LOAD":
            try:
                aligns.append(int(cols[-1], 0))
            except ValueError:
                return False, f"Unparseable LOAD align token {cols[-1]!r}"
    if not aligns:
        return False, "Zero PT_LOAD segments reported by readelf"
    bad = [a for a in aligns if a < PAGE_SIZE_16KB or (a & (a - 1)) != 0]
    if bad:
        return False, f"Non-16KB PT_LOAD align(s) from readelf: {[hex(a) for a in bad]}"
    return True, ", ".join(hex(a) for a in aligns)


def inspect_apk_zip_16kb_offsets(apk_path: Path) -> tuple[list[str], list[str]]:
    ok_entries: list[str] = []
    errors: list[str] = []
    with zipfile.ZipFile(apk_path, "r") as zf, apk_path.open("rb") as raw:
        for info in zf.infolist():
            if not (info.filename.startswith("lib/") and info.filename.endswith(".so")):
                continue
            if info.compress_type != zipfile.ZIP_STORED:
                errors.append(
                    f"{info.filename}: compressed (method={info.compress_type}); must be ZIP_STORED (useLegacyPackaging=false)"
                )
                continue
            raw.seek(info.header_offset)
            lfh = raw.read(30)
            if len(lfh) != 30 or lfh[:4] != b"PK\x03\x04":
                errors.append(f"{info.filename}: corrupt ZIP local file header at {info.header_offset}")
                continue
            fname_len, extra_len = struct.unpack_from("<HH", lfh, 26)
            data_offset = info.header_offset + 30 + fname_len + extra_len
            if data_offset % PAGE_SIZE_16KB != 0:
                errors.append(
                    f"{info.filename}: payload offset 0x{data_offset:x} is NOT 16 KB aligned (mod 16384 = {data_offset % PAGE_SIZE_16KB})"
                )
            else:
                ok_entries.append(f"{info.filename}@0x{data_offset:x}")
    return ok_entries, errors


def _read_uleb128(data: bytes, offset: int) -> tuple[int, int]:
    result = 0
    shift = 0
    pos = offset
    while pos < len(data):
        byte = data[pos]
        pos += 1
        result |= (byte & 0x7F) << shift
        if (byte & 0x80) == 0:
            break
        shift += 7
    return result, pos


def parse_dex_descriptors(data: bytes) -> tuple[set[str], set[str], list[str]]:
    if len(data) < 112 or data[:4] != b"dex\n" or data[7:8] != b"\x00":
        raise ValueError("Invalid DEX header magic or truncated DEX file")
    string_ids_size, string_ids_off, type_ids_size, type_ids_off = struct.unpack_from("<IIII", data, 56)
    class_defs_size, class_defs_off = struct.unpack_from("<II", data, 96)
    if string_ids_off + string_ids_size * 4 > len(data):
        raise ValueError("Truncated DEX string_ids table")
    if type_ids_off + type_ids_size * 4 > len(data):
        raise ValueError("Truncated DEX type_ids table")
    if class_defs_off + class_defs_size * 32 > len(data):
        raise ValueError("Truncated DEX class_defs table")

    all_strings: list[str] = []
    for idx in range(string_ids_size):
        (str_data_off,) = struct.unpack_from("<I", data, string_ids_off + idx * 4)
        if str_data_off >= len(data):
            all_strings.append("")
            continue
        _, pos = _read_uleb128(data, str_data_off)
        nul = data.find(b"\x00", pos)
        raw_bytes = data[pos:nul] if nul != -1 else data[pos:]
        all_strings.append(raw_bytes.decode("utf-8", errors="replace"))

    type_list: list[str] = []
    for i in range(type_ids_size):
        (desc_idx,) = struct.unpack_from("<I", data, type_ids_off + i * 4)
        type_list.append(all_strings[desc_idx] if desc_idx < len(all_strings) else "")

    class_defs: set[str] = set()
    for i in range(class_defs_size):
        (class_idx,) = struct.unpack_from("<I", data, class_defs_off + i * 32)
        if class_idx < len(type_list):
            class_defs.add(type_list[class_idx])

    return class_defs, set(type_list), all_strings
