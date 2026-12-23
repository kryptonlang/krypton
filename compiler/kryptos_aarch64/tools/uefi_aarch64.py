#!/usr/bin/env python3
"""uefi_aarch64.py — Gate 2 Slice D: UEFI layouts + PE32+ EFI entry shim builder/validator.

Host reference mirror of stdlib/freestanding/uefi.k plus the PE/EFI wrapper
the kernel image needs (the kernel image is itself the EFI executable).

CLI:
    uefi_aarch64.py --payload FILE [--entry-offset N] --out IMAGE
        Wrap a raw aarch64 code payload (entry at payload offset N) with the
        24-byte EFI entry shim into a PE32+ AArch64 EFI application image.
    uefi_aarch64.py --check IMAGE
        Verify every header field against the PE/COFF + UEFI spec constants
        and the entry shim; exit 2 with "uefi: error: ..." on mismatch.

EFI entry shim (24 bytes, entry RVA 0x1000):
    stp  x29, x30, [sp, #-16]!   0xA9BF7BFD
    mov  x29, sp                 0x910003FD
    bl   <24 + entry_offset>     0x94000000 | ((16 + entry_offset) >> 2)
    movz x0, #0                  ; EFI_SUCCESS
    ldp  x29, x30, [sp], #16     0xA8C17BFD
    ret                          0xD65F03C0
x0 (ImageHandle) and x1 (SystemTable) pass through untouched to the payload.
"""

import struct
import sys

# ── UEFI layouts (64-bit; UINTN = 8) ────────────────────────────────────────
EFI_TABLE_HEADER_SIZE = 24
EFI_TABLE_HEADER_SIGNATURE = 0
EFI_TABLE_HEADER_REVISION = 8
EFI_TABLE_HEADER_HEADER_SIZE = 12
EFI_TABLE_HEADER_CRC32 = 16
EFI_TABLE_HEADER_RESERVED = 20

EFI_SYSTEM_TABLE_SIZE = 120
EFI_ST_HDR = 0
EFI_ST_FIRMWARE_VENDOR = 24
EFI_ST_FIRMWARE_REVISION = 32
EFI_ST_CONSOLE_IN_HANDLE = 40
EFI_ST_CON_IN = 48
EFI_ST_CONSOLE_OUT_HANDLE = 56
EFI_ST_CON_OUT = 64
EFI_ST_STDERR_HANDLE = 72
EFI_ST_STD_ERR = 80
EFI_ST_RUNTIME_SERVICES = 88
EFI_ST_BOOT_SERVICES = 96
EFI_ST_NUMBER_OF_TABLE_ENTRIES = 104
EFI_ST_CONFIGURATION_TABLE = 112

EFI_MEMORY_DESCRIPTOR_SIZE = 40
EFI_MD_TYPE = 0
EFI_MD_PAD = 4
EFI_MD_PHYSICAL_START = 8
EFI_MD_VIRTUAL_START = 16
EFI_MD_NUMBER_OF_PAGES = 24
EFI_MD_ATTRIBUTE = 32

EFI_MEMORY_TYPES = {
    "EFI_RESERVED_MEMORY_TYPE": 0, "EFI_LOADER_CODE": 1, "EFI_LOADER_DATA": 2,
    "EFI_BOOT_SERVICES_CODE": 3, "EFI_BOOT_SERVICES_DATA": 4,
    "EFI_RUNTIME_SERVICES_CODE": 5, "EFI_RUNTIME_SERVICES_DATA": 6,
    "EFI_CONVENTIONAL_MEMORY": 7, "EFI_UNUSABLE_MEMORY": 8,
    "EFI_ACPI_RECLAIM_MEMORY": 9, "EFI_ACPI_MEMORY_NVS": 10,
    "EFI_MEMORY_MAPPED_IO": 11, "EFI_MEMORY_MAPPED_IO_PORT_SPACE": 12,
    "EFI_PAL_CODE": 13, "EFI_PERSISTENT_MEMORY": 14,
}
EFI_SUCCESS = 0
EFI_ERROR_BIT = 1 << 63

# ── PE/COFF constants ───────────────────────────────────────────────────────
PE_DOS_OFFSET_LFANEW = 0x3C
PE_LFANEW = 0x40
PE_MACHINE_ARM64 = 0xAA64
PE_CHARACTERISTICS = 0x0022  # EXECUTABLE_IMAGE | LARGE_ADDRESS_AWARE
PE_OPTIONAL_HDR_SIZE = 0xF0
PE_MAGIC_PE32PLUS = 0x20B
PE_IMAGE_BASE = 0x400000
PE_SECTION_ALIGNMENT = 0x1000
PE_FILE_ALIGNMENT = 0x200
PE_SIZE_OF_HEADERS = 0x200
PE_SUBSYSTEM_EFI_APPLICATION = 10
PE_NUMBER_OF_RVA_AND_SIZES = 16
PE_SECTION_CHARACTERISTICS = 0x60000020  # CNT_CODE | MEM_EXECUTE | MEM_READ
PE_TEXT_RVA = 0x1000
PE_SECTION_HDR_OFF = 0x148
SHIM_SIZE = 24
SHIM_WORDS = (0xA9BF7BFD, 0x910003FD, None, 0xD2800000, 0xA8C17BFD, 0xD65F03C0)


class UefiError(Exception):
    pass


def read_u16(buf, off):
    return struct.unpack_from("<H", buf, off)[0]


def read_u32(buf, off):
    return struct.unpack_from("<I", buf, off)[0]


def read_u64(buf, off):
    return struct.unpack_from("<Q", buf, off)[0]


def write_u16(buf, off, v):
    struct.pack_into("<H", buf, off, v & 0xFFFF)


def write_u32(buf, off, v):
    struct.pack_into("<I", buf, off, v & 0xFFFFFFFF)


def write_u64(buf, off, v):
    struct.pack_into("<Q", buf, off, v & 0xFFFFFFFFFFFFFFFF)


def pack_table_header(signature, revision, header_size, crc32=0, reserved=0):
    b = bytearray(EFI_TABLE_HEADER_SIZE)
    write_u64(b, EFI_TABLE_HEADER_SIGNATURE, signature)
    write_u32(b, EFI_TABLE_HEADER_REVISION, revision)
    write_u32(b, EFI_TABLE_HEADER_HEADER_SIZE, header_size)
    write_u32(b, EFI_TABLE_HEADER_CRC32, crc32)
    write_u32(b, EFI_TABLE_HEADER_RESERVED, reserved)
    return bytes(b)


def pack_system_table(firmware_vendor=0, firmware_revision=0, console_in_handle=0,
                      con_in=0, console_out_handle=0, con_out=0, stderr_handle=0,
                      std_err=0, runtime_services=0, boot_services=0,
                      number_of_table_entries=0, configuration_table=0):
    b = bytearray(EFI_SYSTEM_TABLE_SIZE)
    b[0:EFI_TABLE_HEADER_SIZE] = pack_table_header(
        0x5453595320494249, 0x00020046, EFI_SYSTEM_TABLE_SIZE)
    write_u64(b, EFI_ST_FIRMWARE_VENDOR, firmware_vendor)
    write_u32(b, EFI_ST_FIRMWARE_REVISION, firmware_revision)
    write_u64(b, EFI_ST_CONSOLE_IN_HANDLE, console_in_handle)
    write_u64(b, EFI_ST_CON_IN, con_in)
    write_u64(b, EFI_ST_CONSOLE_OUT_HANDLE, console_out_handle)
    write_u64(b, EFI_ST_CON_OUT, con_out)
    write_u64(b, EFI_ST_STDERR_HANDLE, stderr_handle)
    write_u64(b, EFI_ST_STD_ERR, std_err)
    write_u64(b, EFI_ST_RUNTIME_SERVICES, runtime_services)
    write_u64(b, EFI_ST_BOOT_SERVICES, boot_services)
    write_u64(b, EFI_ST_NUMBER_OF_TABLE_ENTRIES, number_of_table_entries)
    write_u64(b, EFI_ST_CONFIGURATION_TABLE, configuration_table)
    return bytes(b)


def pack_memory_descriptor(mem_type, phys_start, virt_start=0, number_of_pages=0, attribute=0, pad=0):
    b = bytearray(EFI_MEMORY_DESCRIPTOR_SIZE)
    write_u32(b, EFI_MD_TYPE, mem_type)
    write_u32(b, EFI_MD_PAD, pad)
    write_u64(b, EFI_MD_PHYSICAL_START, phys_start)
    write_u64(b, EFI_MD_VIRTUAL_START, virt_start)
    write_u64(b, EFI_MD_NUMBER_OF_PAGES, number_of_pages)
    write_u64(b, EFI_MD_ATTRIBUTE, attribute)
    return bytes(b)


def _align_up(v, a):
    return (v + a - 1) // a * a


class PeError(Exception):
    pass


def build_efi_shim(entry_offset):
    if entry_offset < 0 or entry_offset % 4 != 0:
        raise PeError("entry offset %d must be a non-negative multiple of 4" % entry_offset)
    disp = SHIM_SIZE + entry_offset - 8
    imm26 = disp >> 2
    if imm26 > 0x03FFFFFF:
        raise PeError("entry offset %d out of BL range" % entry_offset)
    bl = 0x94000000 | imm26
    return struct.pack("<6I", SHIM_WORDS[0], SHIM_WORDS[1], bl, SHIM_WORDS[3],
                       SHIM_WORDS[4], SHIM_WORDS[5])


def build_pe_efi(payload, entry_offset=0):
    if len(payload) == 0:
        raise PeError("empty payload")
    if entry_offset < 0 or entry_offset >= len(payload):
        raise PeError("entry offset %d outside payload (len %d)" % (entry_offset, len(payload)))
    text = build_efi_shim(entry_offset) + bytes(payload)
    raw_size = _align_up(len(text), PE_FILE_ALIGNMENT)
    size_of_image = _align_up(PE_TEXT_RVA + len(text), PE_SECTION_ALIGNMENT)
    img = bytearray(PE_SIZE_OF_HEADERS + raw_size)

    # DOS header: "MZ" + e_lfanew = 0x40
    img[0:2] = b"MZ"
    write_u32(img, PE_DOS_OFFSET_LFANEW, PE_LFANEW)
    # PE signature
    img[PE_LFANEW:PE_LFANEW + 4] = b"PE\0\0"
    # COFF File Header (20 bytes at 0x44)
    write_u16(img, 0x44, PE_MACHINE_ARM64)
    write_u16(img, 0x46, 1)                      # NumberOfSections
    write_u32(img, 0x48, 0)                      # TimeDateStamp
    write_u32(img, 0x4C, 0)                      # PointerToSymbolTable
    write_u32(img, 0x50, 0)                      # NumberOfSymbols
    write_u16(img, 0x54, PE_OPTIONAL_HDR_SIZE)
    write_u16(img, 0x56, PE_CHARACTERISTICS)
    # Optional Header PE32+ (0xF0 bytes at 0x58)
    write_u16(img, 0x58, PE_MAGIC_PE32PLUS)
    write_u32(img, 0x5C, len(text))              # SizeOfCode
    write_u32(img, 0x68, PE_TEXT_RVA)            # AddressOfEntryPoint
    write_u32(img, 0x6C, PE_TEXT_RVA)            # BaseOfCode
    write_u64(img, 0x70, PE_IMAGE_BASE)          # ImageBase
    write_u32(img, 0x78, PE_SECTION_ALIGNMENT)
    write_u32(img, 0x7C, PE_FILE_ALIGNMENT)
    write_u32(img, 0x90, size_of_image)          # SizeOfImage
    write_u32(img, 0x94, PE_SIZE_OF_HEADERS)     # SizeOfHeaders
    write_u16(img, 0x9C, PE_SUBSYSTEM_EFI_APPLICATION)
    write_u32(img, 0xC4, PE_NUMBER_OF_RVA_AND_SIZES)
    # Section header (.text, 40 bytes at 0x148)
    img[PE_SECTION_HDR_OFF:PE_SECTION_HDR_OFF + 8] = b".text\0\0\0"
    write_u32(img, 0x150, len(text))             # VirtualSize
    write_u32(img, 0x154, PE_TEXT_RVA)           # VirtualAddress
    write_u32(img, 0x158, raw_size)              # SizeOfRawData
    write_u32(img, 0x15C, PE_SIZE_OF_HEADERS)    # PointerToRawData
    write_u32(img, 0x16C, PE_SECTION_CHARACTERISTICS)
    # Section data at 0x200
    img[PE_SIZE_OF_HEADERS:PE_SIZE_OF_HEADERS + len(text)] = text
    return bytes(img)


def check_pe_efi(data):
    if len(data) < PE_SIZE_OF_HEADERS:
        raise PeError("image smaller than SizeOfHeaders (%d < %d)" % (len(data), PE_SIZE_OF_HEADERS))
    if data[0:2] != b"MZ":
        raise PeError("missing DOS magic 'MZ'")
    lfanew = read_u32(data, PE_DOS_OFFSET_LFANEW)
    if lfanew != PE_LFANEW:
        raise PeError("e_lfanew 0x%x != 0x%x" % (lfanew, PE_LFANEW))
    if data[PE_LFANEW:PE_LFANEW + 4] != b"PE\0\0":
        raise PeError("missing PE signature")
    machine = read_u16(data, 0x44)
    if machine != PE_MACHINE_ARM64:
        raise PeError("Machine 0x%x != IMAGE_FILE_MACHINE_ARM64 (0xAA64)" % machine)
    if read_u16(data, 0x46) != 1:
        raise PeError("NumberOfSections %d != 1" % read_u16(data, 0x46))
    if read_u16(data, 0x54) != PE_OPTIONAL_HDR_SIZE:
        raise PeError("SizeOfOptionalHeader %d != 0xF0" % read_u16(data, 0x54))
    if read_u16(data, 0x56) != PE_CHARACTERISTICS:
        raise PeError("Characteristics 0x%x != 0x0022" % read_u16(data, 0x56))
    magic = read_u16(data, 0x58)
    if magic != PE_MAGIC_PE32PLUS:
        raise PeError("OptionalHeader Magic 0x%x != 0x20B (PE32+)" % magic)
    entry = read_u32(data, 0x68)
    if entry != PE_TEXT_RVA:
        raise PeError("AddressOfEntryPoint 0x%x != 0x1000" % entry)
    if read_u32(data, 0x6C) != PE_TEXT_RVA:
        raise PeError("BaseOfCode != 0x1000")
    if read_u64(data, 0x70) != PE_IMAGE_BASE:
        raise PeError("ImageBase 0x%x != 0x400000" % read_u64(data, 0x70))
    if read_u32(data, 0x78) != PE_SECTION_ALIGNMENT:
        raise PeError("SectionAlignment != 0x1000")
    if read_u32(data, 0x7C) != PE_FILE_ALIGNMENT:
        raise PeError("FileAlignment != 0x200")
    size_of_image = read_u32(data, 0x90)
    if read_u32(data, 0x94) != PE_SIZE_OF_HEADERS:
        raise PeError("SizeOfHeaders != 0x200")
    if read_u16(data, 0x9C) != PE_SUBSYSTEM_EFI_APPLICATION:
        raise PeError("Subsystem 0x%x != IMAGE_SUBSYSTEM_EFI_APPLICATION (10)" % read_u16(data, 0x9C))
    if read_u32(data, 0xC4) != PE_NUMBER_OF_RVA_AND_SIZES:
        raise PeError("NumberOfRvaAndSizes != 16")
    if data[PE_SECTION_HDR_OFF:PE_SECTION_HDR_OFF + 6] != b".text\0":
        raise PeError("section name != .text")
    vsize = read_u32(data, 0x150)
    if read_u32(data, 0x154) != PE_TEXT_RVA:
        raise PeError("section VirtualAddress != 0x1000")
    raw_size = read_u32(data, 0x158)
    if raw_size != _align_up(vsize, PE_FILE_ALIGNMENT):
        raise PeError("SizeOfRawData %d != align_up(VirtualSize %d, 0x200)" % (raw_size, vsize))
    if read_u32(data, 0x15C) != PE_SIZE_OF_HEADERS:
        raise PeError("PointerToRawData != 0x200")
    if read_u32(data, 0x16C) != PE_SECTION_CHARACTERISTICS:
        raise PeError("section Characteristics 0x%x != 0x60000020" % read_u32(data, 0x16C))
    if read_u32(data, 0x5C) != vsize:
        raise PeError("SizeOfCode %d != VirtualSize %d" % (read_u32(data, 0x5C), vsize))
    if size_of_image != _align_up(PE_TEXT_RVA + vsize, PE_SECTION_ALIGNMENT):
        raise PeError("SizeOfImage 0x%x inconsistent with VirtualSize" % size_of_image)
    if len(data) != PE_SIZE_OF_HEADERS + raw_size:
        raise PeError("image size %d != 0x200 + SizeOfRawData %d" % (len(data), raw_size))
    # Entry shim
    words = struct.unpack_from("<6I", data, PE_SIZE_OF_HEADERS)
    if words[0] != SHIM_WORDS[0]:
        raise PeError("shim[0] 0x%08x != stp x29, x30, [sp, #-16]! (0xa9bf7bfd)" % words[0])
    if words[1] != SHIM_WORDS[1]:
        raise PeError("shim[1] 0x%08x != mov x29, sp (0x910003fd)" % words[1])
    bl = words[2]
    if (bl & 0xFC000000) != 0x94000000:
        raise PeError("shim[2] 0x%08x is not BL" % bl)
    disp = (bl & 0x03FFFFFF) << 2
    if disp & 0x08000000:
        disp -= 0x10000000
    target = 8 + disp
    entry_offset = target - SHIM_SIZE
    if entry_offset < 0 or entry_offset >= vsize - SHIM_SIZE:
        raise PeError("shim BL target offset %d outside payload" % entry_offset)
    if entry_offset % 4 != 0:
        raise PeError("shim BL target offset %d not word aligned" % entry_offset)
    if words[3] != SHIM_WORDS[3]:
        raise PeError("shim[3] 0x%08x != movz x0, #0 (0xd2800000)" % words[3])
    if words[4] != SHIM_WORDS[4]:
        raise PeError("shim[4] 0x%08x != ldp x29, x30, [sp], #16 (0xa8c17bfd)" % words[4])
    if words[5] != SHIM_WORDS[5]:
        raise PeError("shim[5] 0x%08x != ret (0xd65f03c0)" % words[5])
    return {
        "entry_rva": entry,
        "entry_offset": entry_offset,
        "text_size": vsize,
        "raw_size": raw_size,
        "size_of_image": size_of_image,
        "payload": data[PE_SIZE_OF_HEADERS + SHIM_SIZE:PE_SIZE_OF_HEADERS + vsize],
    }


def main(argv):
    usage = ("usage: uefi_aarch64.py --payload FILE [--entry-offset N] --out IMAGE\n"
             "       uefi_aarch64.py --check IMAGE\n")
    args = argv[1:]
    if len(args) == 2 and args[0] == "--check":
        try:
            info = check_pe_efi(open(args[1], "rb").read())
        except (PeError, OSError) as e:
            sys.stderr.write("uefi: error: %s\n" % e)
            return 2
        print("uefi: OK %s: PE32+ AArch64 EFI application, entry RVA 0x%x -> payload offset %d, "
              "text %d bytes, image %d bytes"
              % (args[1], info["entry_rva"], info["entry_offset"], info["text_size"], info["size_of_image"]))
        return 0
    payload_path = None
    out_path = None
    entry_offset = 0
    i = 0
    while i < len(args):
        if args[i] == "--payload":
            payload_path = args[i + 1]
            i += 2
        elif args[i] == "--out":
            out_path = args[i + 1]
            i += 2
        elif args[i] == "--entry-offset":
            entry_offset = int(args[i + 1], 0)
            i += 2
        else:
            sys.stderr.write(usage)
            return 2
    if not payload_path or not out_path:
        sys.stderr.write(usage)
        return 2
    try:
        img = build_pe_efi(open(payload_path, "rb").read(), entry_offset)
        check_pe_efi(img)
    except (PeError, OSError) as e:
        sys.stderr.write("uefi: error: %s\n" % e)
        return 2
    with open(out_path, "wb") as f:
        f.write(img)
    print("uefi: OK %s (%d bytes, PE32+ AArch64 EFI application, entry RVA 0x1000)"
          % (out_path, len(img)))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
