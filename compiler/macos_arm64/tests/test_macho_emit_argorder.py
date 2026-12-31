#!/usr/bin/env python3
"""Regression: macho_emit.py must reverse args for BUILTIN/CALL with argc>3.

Bug: emitter only swapped for argc==2/3; argc>3 (e.g. sockConnect 7 args)
left args in LIFO pop order, so the C callee received them reversed.

Also verifies the save/restore of callee-saved regs happens AFTER popping
args (so x19 pop side-effects are not undone by restore).
"""
import importlib.util, sys, os

HERE = os.path.dirname(os.path.abspath(__file__))
EMIT = os.path.join(HERE, "..", "macho_emit.py")

def load():
    spec = importlib.util.spec_from_file_location("macho_emit", EMIT)
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m

def emit_ir(m, ir):
    # process_ir returns (asm, strs) in the source emitter
    return m.process_ir(ir)

def test_builtin_7args_reversed():
    m = load()
    ir = """FUNC __main__ 0
PUSH 1
PUSH 2
PUSH 3
PUSH 4
PUSH 5
PUSH 6
PUSH 7
BUILTIN sockConnect 7
POP
END
"""
    asm, _ = emit_ir(m, ir)
    # Expect generic pairwise reversal for 7 args: swap (0,6),(1,5),(2,4)
    assert "mov x9, x0" in asm
    assert "mov x0, x6" in asm
    assert "mov x6, x9" in asm
    assert "mov x9, x1" in asm
    assert "mov x1, x5" in asm
    assert "mov x5, x9" in asm
    assert "mov x9, x2" in asm
    assert "mov x2, x4" in asm
    assert "mov x4, x9" in asm
    # must not use the old broken 3-arg-only special case for argc!=2/3
    # (hard to assert absence generically, but the presence of 0<->6 swap is decisive)
    # ensure pops happen before save/restore (pop_to_reg emits ldr xN, [x19], #16)
    pop_idx = asm.find("ldr x6, [x19], #16")
    save_idx = asm.find("stp x19, x20, [sp, #-16]!")
    call_idx = asm.find("bl _krt_sockConnect")
    restore_idx = asm.find("ldp x19, x20, [sp], #16")
    assert pop_idx != -1 and save_idx != -1 and call_idx != -1 and restore_idx != -1
    assert pop_idx < save_idx < call_idx < restore_idx, (
        f"order wrong: pop={pop_idx} save={save_idx} call={call_idx} restore={restore_idx}")

def test_call_4args_reversed():
    m = load()
    ir = """FUNC foo 4
PARAM a
PARAM b
PARAM c
PARAM d
LOAD a
RETURN
END

FUNC __main__ 0
PUSH 10
PUSH 20
PUSH 30
PUSH 40
CALL foo 4
POP
END
"""
    asm, _ = emit_ir(m, ir)
    # 4 args: swap (0,3),(1,2)
    assert "mov x0, x3" in asm
    assert "mov x3, x9" in asm
    assert "mov x1, x2" in asm
    assert "mov x2, x9" in asm

def main():
    tests = [test_builtin_7args_reversed, test_call_4args_reversed]
    failed = 0
    for t in tests:
        try:
            t()
            print(f"OK  {t.__name__}")
        except Exception as e:
            print(f"FAIL {t.__name__}: {e}")
            failed += 1
    if failed:
        sys.exit(1)
    print(f"ALL {len(tests)} PASSED")

if __name__ == "__main__":
    main()
