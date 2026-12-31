# Starts a packaged windowed program as a double click does and checks that it opens
# straight in its window; with -Video it also films the window (ffmpeg makes the film).
# `run-ui-demo' (src/window.lisp) runs it on the program it has just unpacked:
#
#   pwsh -NoProfile -File start-window.ps1 -Program <exe> -Title <window title> [-Video <mp4>]
#
# The program must take `--close-after N' and have a button named "Say hello".
# Exit code 0 when every check held. Windows only.
param(
    [Parameter(Mandatory)] [string] $Program,
    [Parameter(Mandatory)] [string] $Title,
    [int] $Seconds = 7,
    [string] $Video
)
$ErrorActionPreference = 'Stop'
$script:failures = 0
$culture = [Globalization.CultureInfo]::InvariantCulture

function Test-Demo($ok, $what) {
    if (-not $ok) { $script:failures++ }
    '{0} {1}' -f $(if ($ok) { 'ok  ' } else { 'FAIL' }), $what
}

function Wait-For([scriptblock] $condition, [int] $timeout = 20) {
    $until = [DateTime]::UtcNow.AddSeconds($timeout)
    while ([DateTime]::UtcNow -lt $until) {
        $value = & $condition
        if ($value) { return $value }
        Start-Sleep -Milliseconds 50
    }
}

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes, System.Drawing
Add-Type -Namespace Demo -Name Native -UsingNamespace System.Text, System.Collections.Generic -MemberDefinition @'
public struct Rect { public int Left, Top, Right, Bottom; }
delegate bool Visitor(IntPtr window, IntPtr data);
[DllImport("user32.dll")] static extern bool EnumWindows(Visitor visitor, IntPtr data);
[DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int GetClassName(IntPtr window, StringBuilder name, int size);
[DllImport("user32.dll")] public static extern bool IsWindowVisible(IntPtr window);
[DllImport("user32.dll")] public static extern bool SetProcessDpiAwarenessContext(IntPtr context);
[DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr window, out Rect rect);
[DllImport("user32.dll")] public static extern bool PrintWindow(IntPtr window, IntPtr context, uint flags);
[DllImport("dwmapi.dll")] public static extern int DwmGetWindowAttribute(IntPtr window, int attribute, out Rect rect, int size);
// The visible windows of the console host and of Windows Terminal.
public static List<long> ConsoleWindows() {
    var found = new List<long>();
    EnumWindows((window, data) => {
        var name = new StringBuilder(256);
        GetClassName(window, name, name.Capacity);
        var text = name.ToString();
        if (IsWindowVisible(window) && (text == "ConsoleWindowClass" || text == "CASCADIA_HOSTING_WINDOW_CLASS"))
            found.Add(window.ToInt64());
        return true;
    }, IntPtr.Zero);
    return found;
}
'@
# Window rectangles in physical pixels, as the window draws itself.
[void] [Demo.Native]::SetProcessDpiAwarenessContext([IntPtr] (-4))

function Get-Children([int] $id) {
    # The program's child processes and theirs.
    foreach ($child in Get-CimInstance Win32_Process -Filter "ParentProcessId=$id") {
        $child
        Get-Children $child.ProcessId
    }
}

function Get-Named($window, [string] $name) {
    # An element of the window as assistive technology sees it.
    $condition = [Windows.Automation.PropertyCondition]::new([Windows.Automation.AutomationElement]::NameProperty, $name)
    $window.FindFirst([Windows.Automation.TreeScope]::Descendants, $condition)
}

function Start-Film([IntPtr] $handle, [string] $directory) {
    # A thread that saves pictures of the window until it closes. PrintWindow has the
    # window draw itself, so nothing else of the desktop can get into a picture (a grab
    # of the screen would show whatever lies over the window).
    Start-ThreadJob -ArgumentList $handle, $directory {
        param($handle, $directory)
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $outer = [Demo.Native+Rect]::new(); $seen = [Demo.Native+Rect]::new()
        while ([Demo.Native]::IsWindowVisible($handle)) {
            $at = $clock.ElapsedMilliseconds
            # The seen frame is smaller than the window's rectangle: cut the invisible border.
            [void] [Demo.Native]::GetWindowRect($handle, [ref] $outer)
            if ([Demo.Native]::DwmGetWindowAttribute($handle, 9, [ref] $seen, 16) -ne 0) { break }
            $picture = [Drawing.Bitmap]::new($outer.Right - $outer.Left, $outer.Bottom - $outer.Top)
            $graphics = [Drawing.Graphics]::FromImage($picture)
            $context = $graphics.GetHdc()
            $drawn = [Demo.Native]::PrintWindow($handle, $context, 2)
            $graphics.ReleaseHdc($context); $graphics.Dispose()
            if ($drawn) {
                $width = $seen.Right - $seen.Left; $height = $seen.Bottom - $seen.Top
                $cut = $picture.Clone([Drawing.Rectangle]::new($seen.Left - $outer.Left, $seen.Top - $outer.Top,
                        $width - $width % 2, $height - $height % 2), $picture.PixelFormat)
                $cut.Save((Join-Path $directory ('{0:d6}.png' -f $at)))
                $cut.Dispose()
            }
            $picture.Dispose()
            Start-Sleep -Milliseconds ([Math]::Max(1, 80 - ($clock.ElapsedMilliseconds - $at)))
        }
    }
}

function Write-Film([string] $directory, [string] $file) {
    # Each picture is named after its time in milliseconds; ffmpeg joins them.
    $pictures = @(Get-ChildItem $directory -Filter *.png | Sort-Object Name)
    $list = for ($i = 0; $i -lt $pictures.Count; $i++) {
        "file '$($pictures[$i].Name)'"
        $next = if ($i + 1 -lt $pictures.Count) { [int] $pictures[$i + 1].BaseName } else { [int] $pictures[$i].BaseName + 80 }
        'duration ' + (($next - [int] $pictures[$i].BaseName) / 1000).ToString('0.000', $culture)
    }
    Set-Content (Join-Path $directory 'pictures.txt') $list
    ffmpeg -loglevel error -y -f concat -i (Join-Path $directory 'pictures.txt') -vf 'fps=15' `
        -c:v libx264 -crf 26 -pix_fmt yuv420p -movflags +faststart $file
    Test-Demo ($LASTEXITCODE -eq 0) "ffmpeg made the film from $($pictures.Count) pictures of the window"
}
function Test-Film([string] $file) {
    # It plays (ffprobe decodes and counts the frames), and its pictures are not blank
    # (luma range and spread) and not all the same.
    $probe = ffprobe -v error -count_frames -select_streams v:0 -show_entries 'stream=nb_read_frames,width,height:format=duration' -of json $file | ConvertFrom-Json
    $duration = [double]::Parse($probe.format.duration, $culture)
    $frames = [int] $probe.streams[0].nb_read_frames
    Test-Demo ($duration -gt 2 -and $frames -gt 20) ("the film plays: {0} s, {1} frames, {2}x{3}, {4:N0} bytes" -f
        $duration.ToString('0.0', $culture), $frames, $probe.streams[0].width, $probe.streams[0].height, (Get-Item $file).Length)
    $stats = ffmpeg -loglevel error -i $file -vf 'signalstats,metadata=print:file=-' -an -f null - | Out-String
    $values = { param($key) [regex]::Matches($stats, "signalstats\.$key=([\d.]+)") | ForEach-Object { [double]::Parse($_.Groups[1].Value, $culture) } }
    $low = & $values 'YMIN'; $high = & $values 'YMAX'; $change = & $values 'YDIF'
    $ranges = for ($i = 0; $i -lt $high.Count; $i++) { $high[$i] - $low[$i] }
    $smallest = ($ranges | Measure-Object -Minimum).Minimum
    $moving = @($change | Where-Object { $_ -gt 0.01 }).Count
    Test-Demo ($smallest -gt 100 -and $moving -ge 3) "the film is not blank: luma range at least $smallest of 255 in each frame, the picture changes in $moving frames"
}

$consoles = [Demo.Native]::ConsoleWindows()
# WebView2 keeps a browser profile in %APPDATA%\<executable>. It is removed at the end,
# unless there was one before.
$browserData = Join-Path $env:APPDATA (Split-Path $Program -Leaf)
$keepData = Test-Path $browserData
$pictures = Join-Path ([IO.Path]::GetTempPath()) "hello-window-film-$PID"
$film = $null
$process = $null
try {
    # Start-Process asks the shell, as a double click does: a console program would get
    # a console window of its own here, and no standard streams are handed over.
    $process = Start-Process $Program -ArgumentList '--close-after', $Seconds -WorkingDirectory ([IO.Path]::GetTempPath()) -PassThru
    $handle = Wait-For { $process.Refresh(); if (-not $process.HasExited -and $process.MainWindowTitle -eq $Title) { $process.MainWindowHandle } }
    Test-Demo ($handle -and -not $process.HasExited) "the program is running and its main window is `"$Title`""
    if (-not $handle) { throw 'no window' }
    Test-Demo ([Demo.Native]::IsWindowVisible($handle)) 'the window is visible'
    if ($Video) {
        [void] (New-Item -ItemType Directory $pictures)
        $film = Start-Film $handle $pictures
    }

    $window = [Windows.Automation.AutomationElement]::FromHandle($handle)
    $button = Wait-For { Get-Named $window 'Say hello' } 10
    Test-Demo $button 'the page is there: accessibility (UI Automation) finds the button "Say hello"'
    Test-Demo (Get-Named $window 'The picture of the package') 'it shows the picture, a resource file of the package'
    Test-Demo (Get-Named $window 'Installed from a windows-portable package.') 'it reads "Installed from a windows-portable package."'
    if ($Video) { Start-Sleep -Milliseconds 1200 } # let the film show the window before
    if ($button) { $button.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke() }
    Test-Demo (Wait-For { Get-Named $window 'Hello! Pressed 1 time.' } 5) 'after a press of the button it reads "Hello! Pressed 1 time."'

    # The build machine also has the libraries in cl-repo's store: which ones are open?
    $folder = (Get-Item $Program).DirectoryName
    $names = (Get-ChildItem $folder -Filter *.dll).Name
    $opened = @((Get-Process -Id $process.Id).Modules | Where-Object ModuleName -in $names)
    $outside = @($opened | Where-Object { (Split-Path $_.FileName) -ne $folder })
    Test-Demo ($opened.Count -and -not $outside.Count) "its $($opened.Count) native libraries are the package's own: $(($opened.ModuleName | Sort-Object) -join ', ')"

    $children = @(Get-Children $process.Id)
    $hosts = @($children | Where-Object Name -in 'conhost.exe', 'OpenConsole.exe')
    $new = @([Demo.Native]::ConsoleWindows() | Where-Object { $_ -notin $consoles })
    Test-Demo ($hosts.Count -eq 0 -and $new.Count -eq 0) "no console: $($hosts.Count) console hosts under the program, $($new.Count) new console windows"
    "     child processes: $(($children.Name | Sort-Object -Unique) -join ', ')"

    [void] $process.WaitForExit(($Seconds + 15) * 1000)
    Test-Demo $process.HasExited 'it closed its window by itself'
    if ($process.HasExited) { Test-Demo ($process.ExitCode -eq 0) "exit code $($process.ExitCode)" }
    $gone = Wait-For { -not @($children | Where-Object { Get-Process -Id $_.ProcessId -ErrorAction Ignore }).Count } 15
    Test-Demo $gone 'no process of it is left'
    if ($film) {
        [void] ($film | Wait-Job -Timeout 10 | Receive-Job)
        Write-Film $pictures $Video
        Test-Film $Video
    }
} finally {
    # Only what this script started.
    if ($process -and -not $process.HasExited) { $process.Kill($true) }
    if ($film) { Remove-Job $film -Force }
    Remove-Item -Recurse -Force $pictures -ErrorAction Ignore
    if (-not $keepData) {
        [void] (Wait-For { Remove-Item -Recurse -Force $browserData -ErrorAction Ignore; -not (Test-Path $browserData) } 10)
    }
}
exit [int] ($script:failures -gt 0)
