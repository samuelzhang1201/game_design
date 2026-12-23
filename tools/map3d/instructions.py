#!/usr/bin/env python3
"""The processor instructions a running program has retired so far, all threads (macOS only).

The bench's --load reads it before and after a row: the same work takes the same instructions
however fast the processor runs just then, where its CPU time can double on a low battery.

    python3 tools/map3d/instructions.py <pid>
"""
import ctypes
import sys

RUSAGE_INFO_V4 = 4
FIELDS = 35  # the 64-bit counters after the uuid in struct rusage_info_v4 (sys/resource.h)
INSTRUCTIONS = 29  # ri_instructions among them


class RusageInfoV4(ctypes.Structure):
    _fields_ = [("uuid", ctypes.c_uint8 * 16), ("counters", ctypes.c_uint64 * FIELDS)]


def main() -> int:
    info = RusageInfoV4()
    lib = ctypes.CDLL("/usr/lib/libproc.dylib")
    if lib.proc_pid_rusage(int(sys.argv[1]), RUSAGE_INFO_V4, ctypes.byref(info)) != 0:
        return 1
    print(info.counters[INSTRUCTIONS])
    return 0


if __name__ == "__main__":
    sys.exit(main())
