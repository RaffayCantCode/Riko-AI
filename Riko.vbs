' Portable silent launcher for Riko AI (zero console window).
' Works on any Windows PC: uses exported Riko.exe if present, else auto-locates Godot 4.

Set WshShell = CreateObject("WScript.Shell")
Set FSO = CreateObject("Scripting.FileSystemObject")
RepoDir = FSO.GetParentFolderName(WScript.ScriptFullName)

' 1. If a standalone exported Riko.exe sits next to this script, run it directly
If FSO.FileExists(RepoDir & "\Riko.exe") Then
    WshShell.Run """" & RepoDir & "\Riko.exe""", 1, False
    WScript.Quit 0
End If

' 2. Auto-locate Godot 4 executable (GODOT_PATH env var -> PATH -> Downloads / Program Files)
GodotExe = FindGodot()
If GodotExe = "" Then
    MsgBox "Could not find Godot 4 automatically." & vbCrLf & _
           "Install Godot 4 (godotengine.org) or set the GODOT_PATH environment variable.", _
           vbExclamation, "Riko AI Launcher"
    WScript.Quit 1
End If

WshShell.Run """" & GodotExe & """ --path """ & RepoDir & "\game""", 1, False

Function FindGodot()
    Dim envPath, userProfile, p, folder, subf, f
    envPath = WshShell.ExpandEnvironmentStrings("%GODOT_PATH%")
    If envPath <> "" And envPath <> "%GODOT_PATH%" And FSO.FileExists(envPath) Then
        FindGodot = envPath
        Exit Function
    End If

    ' Check PATH via where.exe
    On Error Resume Next
    Dim execObj, line
    Set execObj = WshShell.Exec("where.exe godot4 godot")
    Do While Not execObj.StdOut.AtEndOfStream
        line = Trim(execObj.StdOut.ReadLine())
        If line <> "" And FSO.FileExists(line) Then
            FindGodot = line
            Exit Function
        End If
    Loop
    On Error GoTo 0

    ' Scan common folders (Downloads, Program Files, C:\Godot)
    userProfile = WshShell.ExpandEnvironmentStrings("%USERPROFILE%")
    Dim roots
    roots = Array(userProfile & "\Downloads", "C:\Godot", "C:\Program Files\Godot", "C:\Program Files")
    For Each p In roots
        If FSO.FolderExists(p) Then
            Set folder = FSO.GetFolder(p)
            For Each f In folder.Files
                If LCase(Right(f.Name, 4)) = ".exe" And InStr(LCase(f.Name), "godot") > 0 And InStr(LCase(f.Name), "console") = 0 Then
                    FindGodot = f.Path
                    Exit Function
                End If
            Next
            For Each subf In folder.SubFolders
                If InStr(LCase(subf.Name), "godot") > 0 Then
                    For Each f In subf.Files
                        If LCase(Right(f.Name, 4)) = ".exe" And InStr(LCase(f.Name), "godot") > 0 And InStr(LCase(f.Name), "console") = 0 Then
                            FindGodot = f.Path
                            Exit Function
                        End If
                    Next
                End If
            Next
        End If
    Next
    FindGodot = ""
End Function
