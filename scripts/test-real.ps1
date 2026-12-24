param(
    [Parameter(Mandatory)][string]$Directory,
    [string]$Exe
)
$ErrorActionPreference = 'Stop'
$files = @(Get-ChildItem -LiteralPath $Directory -File |
    Where-Object { $_.Extension -in '.kicad_pcb', '.kicad_sch' })
if (!($files.Extension -contains '.kicad_pcb') -or !($files.Extension -contains '.kicad_sch')) {
    throw 'Expected at least one board and one schematic'
}

if (!$Exe) { $Exe = Join-Path $PSScriptRoot '..\kicad-blood.exe' }
# Separate .NET regex lexer for independent counts, including quoted parentheses.
$lexer = [regex]'(?s)\G(?:[\s\uFEFF]+|[;#][^\r\n]*|(?<open>\()|(?<close>\))|(?<quoted>"(?:[^"\\]|\\.)*")|(?<atom>[^\s()"]+))'
foreach ($file in $files) {
    $source = [IO.File]::ReadAllText($file.FullName)
    $depth = $peak = $lists = $atoms = $strings = $at = 0
    for ($m = $lexer.Match($source); $m.Success; $m = $m.NextMatch()) {
        $at += $m.Length
        if ($m.Groups['open'].Success) {
            $lists++
            $depth++
            if ($depth -gt $peak) { $peak = $depth }
        } elseif ($m.Groups['close'].Success) {
            $depth--
            if ($depth -lt 0) { throw "Unexpected close in $file" }
        } elseif ($m.Groups['quoted'].Success) { $strings++ }
        elseif ($m.Groups['atom'].Success) { $atoms++ }
    }
    if ($depth -ne 0 -or $at -ne $source.Length) { throw "Incomplete scan of $file" }
    $expected = "bytes=$($file.Length) nodes=$($lists + $atoms + $strings) lists=$lists atoms=$atoms strings=$strings depth=$peak"
    $actual = & $Exe sexpr stats $file.FullName
    if ($LASTEXITCODE -ne 0 -or $actual -cne $expected) {
        throw "$file expected '$expected', got '$actual'"
    }
    & $Exe sexpr check $file.FullName
    if ($LASTEXITCODE -ne 0) { throw "Check failed for $file" }
    Write-Output $actual
}
