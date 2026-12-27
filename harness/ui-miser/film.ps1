param([Parameter(Mandatory)][string]$Pictures,[string]$Out="$PSScriptRoot\demo.mp4")
# The film: left the page at phone size, right the window at tablet size, after the same presses.
ffmpeg -y -loglevel error -framerate 10/7 -start_number 1 -i "$Pictures\web-phone-%02d.png" -framerate 10/7 -start_number 1 -i "$Pictures\window-tablet-%02d.png" `
  -filter_complex "[0]scale=-2:1000,pad=iw+20:ih:0:0:gray[a];[1]scale=-2:1000[b];[a][b]hstack,fps=30" -c:v libx264 -pix_fmt yuv420p -crf 23 -movflags +faststart $Out
exit $LASTEXITCODE
