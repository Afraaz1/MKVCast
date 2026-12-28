"""Leaves AetherEngine's benchmark out of the build, because Xcode 26 cannot compile it.

usage: patch_engine.py path/to/checkouts/AetherEngine
Only the engine's own Mac command-line tool uses that file. MKVCast never does.
"""
import os, sys

path = os.path.join(sys.argv[1], "Sources/AetherEngine/Diagnostics/PerFrameBenchmark.swift")
assert os.path.exists(path), "AetherEngine changed; check whether this patch is still needed"
os.chmod(path, 0o644)
with open(path, "w") as file:
    file.write("// Left out of this build by MKVCast's scripts/patch_engine.py\n")
print("Emptied", path)
