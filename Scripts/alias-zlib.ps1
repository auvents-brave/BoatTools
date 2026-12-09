#requires -Version 5

<#
.SYNOPSIS
  Gives vcpkg's static zlib the name the CCurl modulemap links against.

.DESCRIPTION
  zlib's static Windows library has been spelled zlib.lib, zlibstatic.lib and
  libzs.lib across versions, and the Windows jobs build against whatever port
  tree the runner image happens to ship, so the name drifts under us: a cached
  vcpkg tree hides the drift until the cache expires, and the link then fails
  on a name nobody chose. The modulemap autolinks `zs`, so settle the name
  here, once, where a mismatch is a plain failure rather than a missing symbol.

.PARAMETER Triplet
  The vcpkg triplet the libraries were installed for, such as
  x64-windows-static-md.
#>

param([Parameter(Mandatory = $true)][string] $Triplet)

$ErrorActionPreference = 'Stop'

$lib = Join-Path $env:VCPKG_INSTALLATION_ROOT "installed\$Triplet\lib"
$all = Get-ChildItem $lib -Filter *.lib
Write-Host "vcpkg libraries: $($all.Name -join ', ')"

if ($all.Name -contains 'zs.lib') {
    Write-Host 'zs.lib is there'
    exit 0
}

# Every spelling seen so far starts with z or libz. zstd is another library.
$zlib = $all |
    Where-Object { $_.Name -match '^(lib)?z' -and $_.Name -notmatch 'zstd' } |
    Select-Object -First 1
if (-not $zlib) { throw "no zlib static library under $lib" }

Copy-Item $zlib.FullName (Join-Path $lib 'zs.lib')
Write-Host "copied $($zlib.Name) to zs.lib"
