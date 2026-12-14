import sys

from capstone import Cs, CS_ARCH_ARM64, CS_MODE_LITTLE_ENDIAN

data = open(sys.argv[1], "rb").read()
md = Cs(CS_ARCH_ARM64, CS_MODE_LITTLE_ENDIAN)
for i in md.disasm(data, 0x7F000000):
    print(hex(i.address), i.mnemonic, i.op_str)
