# kicad-blood

A clean-room KiCad rewrite in Blood 0.0.22. The foundation reads KiCad
S-expressions and provides integer-nanometre geometry for board tools.
The CLI checks syntax and prints structural counts. It does not yet check
electrical rules or validate board and schematic schemas.

## Build on Windows

Install Blood 0.0.22 and Clang with the Windows linker and SDK. From the
workspace root in PowerShell, adjust the install paths if needed.

```powershell
$env:Path = "$env:LOCALAPPDATA\Programs\Blood\bin;$env:LOCALAPPDATA\Programs\LLVM\bin;$env:Path"
blood --version
blood check
blood test
blood lint
blood build --release -o kicad-blood.exe
.\kicad-blood.exe --version
```

The workspace pins Blood 0.0.22. A plain `blood build` also works and
uses the compiler's default output name, `app.exe`.

## Inspect a design

```powershell
.\kicad-blood.exe version
.\kicad-blood.exe sexpr check .\example.kicad_sch
.\kicad-blood.exe sexpr stats .\example.kicad_pcb
```

Each list, unquoted atom and quoted string contributes one node. Depth
counts nested lists, including the outermost one. Errors include the path
and one-based line and column for syntax errors. Exit codes are 0 for
success, 1 for malformed input or I/O failure and 2 for incorrect usage.
KiCad project files (`.kicad_pro`) use JSON and are outside `sexpr`.

## Test with local files

The unit and generated-property tests run without external designs. To
exercise the release CLI on real files, point the optional script at a
directory containing at least one board and one schematic. It reads every
`.kicad_pcb` and `.kicad_sch` in that directory and compares all statistics
with a separate .NET regex scanner. It never writes to the input directory.

```powershell
.\scripts\test-real.ps1 -Directory ..\hardware-projects\custom-kvm\hardware\kicad
```

See [ARCHITECTURE.md](ARCHITECTURE.md) for the package boundaries, numeric
contracts and guidance on adding subsystems.
