// Copyright 2026 The Krypton Authors.
// Licensed under the Apache License, Version 2.0 (see LICENSE or
// http://www.apache.org/licenses/LICENSE-2.0).
// stdlib/freestanding/uefi.k — UEFI types the Thompson Kernel entry needs
// (Gate 2 Slice D; freestanding subset: constants + pure raw-address
// accessors built on the Slice C MMIO intrinsics, no allocation, no runtime
// calls, no imports).
//
// Layouts are the UEFI spec 64-bit (UINTN = 8) offsets; EFIAPI on aarch64 is
// AAPCS64. Verified against the spec by compiler/kryptos_aarch64/tools/
// test_pte_uefi.sh.

// ── EFI_TABLE_HEADER (24 bytes) ────────────────────────────────────────────
let EFI_TABLE_HEADER_SIZE = 24
let EFI_TABLE_HEADER_SIGNATURE = 0        // UINT64 "IBI SYST"
let EFI_TABLE_HEADER_REVISION = 8         // UINT32
let EFI_TABLE_HEADER_HEADER_SIZE = 12     // UINT32
let EFI_TABLE_HEADER_CRC32 = 16           // UINT32
let EFI_TABLE_HEADER_RESERVED = 20        // UINT32

// ── EFI_SYSTEM_TABLE (120 bytes on 64-bit UEFI) ────────────────────────────
let EFI_SYSTEM_TABLE_SIZE = 120
let EFI_ST_HDR = 0
let EFI_ST_FIRMWARE_VENDOR = 24
let EFI_ST_FIRMWARE_REVISION = 32         // UINT32 (+4 pad)
let EFI_ST_CONSOLE_IN_HANDLE = 40
let EFI_ST_CON_IN = 48
let EFI_ST_CONSOLE_OUT_HANDLE = 56
let EFI_ST_CON_OUT = 64
let EFI_ST_STDERR_HANDLE = 72
let EFI_ST_STD_ERR = 80
let EFI_ST_RUNTIME_SERVICES = 88
let EFI_ST_BOOT_SERVICES = 96
let EFI_ST_NUMBER_OF_TABLE_ENTRIES = 104
let EFI_ST_CONFIGURATION_TABLE = 112

// ── EFI_MEMORY_DESCRIPTOR (40 bytes) ───────────────────────────────────────
let EFI_MEMORY_DESCRIPTOR_SIZE = 40
let EFI_MD_TYPE = 0                       // UINT32
let EFI_MD_PAD = 4                        // UINT32
let EFI_MD_PHYSICAL_START = 8             // UINT64
let EFI_MD_VIRTUAL_START = 16             // UINT64
let EFI_MD_NUMBER_OF_PAGES = 24           // UINT64
let EFI_MD_ATTRIBUTE = 32                 // UINT64

// ── EFI_MEMORY_TYPE ────────────────────────────────────────────────────────
let EFI_RESERVED_MEMORY_TYPE = 0
let EFI_LOADER_CODE = 1
let EFI_LOADER_DATA = 2
let EFI_BOOT_SERVICES_CODE = 3
let EFI_BOOT_SERVICES_DATA = 4
let EFI_RUNTIME_SERVICES_CODE = 5
let EFI_RUNTIME_SERVICES_DATA = 6
let EFI_CONVENTIONAL_MEMORY = 7
let EFI_UNUSABLE_MEMORY = 8
let EFI_ACPI_RECLAIM_MEMORY = 9
let EFI_ACPI_MEMORY_NVS = 10
let EFI_MEMORY_MAPPED_IO = 11
let EFI_MEMORY_MAPPED_IO_PORT_SPACE = 12
let EFI_PAL_CODE = 13
let EFI_PERSISTENT_MEMORY = 14

// ── EFI_STATUS ─────────────────────────────────────────────────────────────
let EFI_SUCCESS = 0

// ── raw-address accessors (Slice C MMIO intrinsics) ────────────────────────
// System table fields (st = EFI_SYSTEM_TABLE physical address).
func uefiStRevision(st) { emit mmioLoad32(st + 8) }
func uefiStHeaderSize(st) { emit mmioLoad32(st + 12) }
func uefiStFirmwareRevision(st) { emit mmioLoad32(st + 32) }
func uefiStConIn(st) { emit mmioLoad64(st + 48) }
func uefiStConOut(st) { emit mmioLoad64(st + 64) }
func uefiStStdErr(st) { emit mmioLoad64(st + 80) }
func uefiStRuntimeServices(st) { emit mmioLoad64(st + 88) }
func uefiStBootServices(st) { emit mmioLoad64(st + 96) }
func uefiStNumberOfTableEntries(st) { emit mmioLoad64(st + 104) }
func uefiStConfigurationTable(st) { emit mmioLoad64(st + 112) }

// Memory descriptor fields (desc = EFI_MEMORY_DESCRIPTOR physical address).
func uefiMdType(desc) { emit mmioLoad32(desc + 0) }
func uefiMdPhysicalStart(desc) { emit mmioLoad64(desc + 8) }
func uefiMdVirtualStart(desc) { emit mmioLoad64(desc + 16) }
func uefiMdNumberOfPages(desc) { emit mmioLoad64(desc + 24) }
func uefiMdAttribute(desc) { emit mmioLoad64(desc + 32) }
