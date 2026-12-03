@echo off
python "%~dp0generate_speech_registers.py" %*
exit /b %errorlevel%
