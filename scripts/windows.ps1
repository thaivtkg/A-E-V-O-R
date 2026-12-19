$ErrorActionPreference='Stop'
$py='.venv\Scripts\python.exe'
$env:PYINSTALLER_ZLIB_COMPRESSION_LEVEL='9'
& $py scripts/icon.py
if ($LASTEXITCODE) { exit 1 }
& $py -m PyInstaller --paths apps --noconfirm --windowed --name Aevor --icon apps/desktop/aevor.ico --add-data "apps/desktop/aevor.ico;." --collect-submodules zeroconf --hidden-import win32timezone --hidden-import uvicorn.protocols.websockets.websockets_sansio_impl apps/desktop/main.py
if ($LASTEXITCODE) { exit 1 }
# Qt Widgets uses raster painting. No OpenGL contexts or Qt translation catalogs.
$qt = 'dist\Aevor\_internal\PySide6'
Remove-Item -LiteralPath "$qt\opengl32sw.dll" -ErrorAction SilentlyContinue
Get-ChildItem -LiteralPath "$qt\translations" -Filter '*.qm' -File | Remove-Item
$smoke = Start-Process -FilePath 'dist\Aevor\Aevor.exe' -ArgumentList '--smoke' -WindowStyle Hidden -PassThru -Wait
if ($smoke.ExitCode) { exit 1 }
$compiler=if(Test-Path .inno\ISCC.exe){'.\.inno\ISCC.exe'}else{'ISCC.exe'}
& $compiler installers/Aevor.iss
exit $LASTEXITCODE
