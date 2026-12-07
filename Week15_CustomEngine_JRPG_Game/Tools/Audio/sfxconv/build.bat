@echo off
call "C:\Program Files\Microsoft Visual Studio\18\Insiders\VC\Auxiliary\Build\vcvars64.bat" >nul
cd /d "%~dp0"
set DEFS=
if exist stb_vorbis.c set DEFS=/DSFXCONV_VORBIS
cl /nologo /O2 /EHsc /std:c++17 /utf-8 /W1 %DEFS% sfxconv.cpp /Fe:sfxconv.exe /link /SUBSYSTEM:CONSOLE
