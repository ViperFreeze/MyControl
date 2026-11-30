@echo off
rem Double-clic : met MyControl a jour avec la derniere version publiee sur GitHub.
powershell -NoProfile -ExecutionPolicy Bypass -Command "Start-Process powershell -Verb RunAs -ArgumentList '-NoProfile -ExecutionPolicy Bypass -File \"%~dp0MyControl-MiseAJour.ps1\"'"
