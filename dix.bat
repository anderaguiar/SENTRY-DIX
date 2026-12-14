@echo off
erl -noshell -pa "%~dp0bin" -s dix_compilador cli -s init stop -extra %*
