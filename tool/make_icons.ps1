# Draws the app icon and writes every size the web and Windows builds use.
# The icon: a white euro sign on navy whose upper bar is an arrow (a euro transfer).
# Run on Windows from the project root:  powershell -File tool\make_icons.ps1
param([string]$Root = (Split-Path -Parent $PSScriptRoot))

Add-Type -AssemblyName System.Drawing
$navy = [System.Drawing.Color]::FromArgb(255, 0x1D, 0x35, 0x57)

# $size: pixels. $maskable: full-bleed background, glyph inside the safe zone.
function New-IconBitmap([int]$size, [bool]$maskable) {
  $bmp = New-Object System.Drawing.Bitmap $size, $size, ([System.Drawing.Imaging.PixelFormat]::Format32bppArgb)
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.SmoothingMode = 'AntiAlias'
  $g.PixelOffsetMode = 'HighQuality'
  $g.Clear([System.Drawing.Color]::Transparent)
  $k = $size / 512.0
  $g.ScaleTransform($k, $k)

  $bg = New-Object System.Drawing.SolidBrush $navy
  if ($maskable) {
    $g.FillRectangle($bg, 0, 0, 512, 512)
  } else {
    $r = 112; $d = 2 * $r
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath
    $p.AddArc(0, 0, $d, $d, 180, 90); $p.AddArc(512 - $d, 0, $d, $d, 270, 90)
    $p.AddArc(512 - $d, 512 - $d, $d, $d, 0, 90); $p.AddArc(0, 512 - $d, $d, $d, 90, 90)
    $p.CloseFigure()
    $g.FillPath($bg, $p)
  }

  # Glyph, designed on a 512 canvas around its centre; smaller for maskable icons.
  $s = if ($maskable) { 0.78 } else { 1.0 }
  $g.TranslateTransform(256, 256); $g.ScaleTransform($s, $s); $g.TranslateTransform(-256, -256)
  # Thicker strokes keep the shape readable at 16-32 px.
  $w = if ($size -le 24) { 50 } elseif ($size -le 48) { 42 } else { 36 }
  $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::White), $w
  $pen.StartCap = 'Round'; $pen.EndCap = 'Round'; $pen.LineJoin = 'Round'

  $cx = 236; $cy = 256; $rad = 116
  $g.DrawArc($pen, $cx - $rad, $cy - $rad, 2 * $rad, 2 * $rad, 52, 256)
  $g.DrawLine($pen, 96, 290, 286, 290)                 # lower bar
  $g.DrawLine($pen, 96, 222, 410, 222)                 # upper bar = arrow shaft
  $head = New-Object System.Drawing.Drawing2D.GraphicsPath
  $head.AddLines([System.Drawing.PointF[]]@(
    (New-Object System.Drawing.PointF 366, 178),
    (New-Object System.Drawing.PointF 410, 222),
    (New-Object System.Drawing.PointF 366, 266)))
  $g.DrawPath($pen, $head)

  $g.Dispose()
  return $bmp
}

function Save-Png([int]$size, [bool]$maskable, [string]$path) {
  $b = New-IconBitmap $size $maskable
  $b.Save($path, [System.Drawing.Imaging.ImageFormat]::Png)
  $b.Dispose()
}

Save-Png 32  $false (Join-Path $Root 'web\favicon.png')
Save-Png 192 $false (Join-Path $Root 'web\icons\Icon-192.png')
Save-Png 512 $false (Join-Path $Root 'web\icons\Icon-512.png')
Save-Png 192 $true  (Join-Path $Root 'web\icons\Icon-maskable-192.png')
Save-Png 512 $true  (Join-Path $Root 'web\icons\Icon-maskable-512.png')

# Windows .ico: PNG-compressed entries, 16 to 256 px.
$sizes = 16, 24, 32, 48, 64, 256
$images = foreach ($n in $sizes) {
  $ms = New-Object System.IO.MemoryStream
  $b = New-IconBitmap $n $false
  $b.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $b.Dispose()
  , $ms.ToArray()
}
$out = New-Object System.IO.MemoryStream
$bw = New-Object System.IO.BinaryWriter $out
$bw.Write([uint16]0); $bw.Write([uint16]1); $bw.Write([uint16]$sizes.Count)
$offset = 6 + 16 * $sizes.Count
for ($i = 0; $i -lt $sizes.Count; $i++) {
  $n = $sizes[$i] % 256
  $bw.Write([byte]$n); $bw.Write([byte]$n); $bw.Write([byte]0); $bw.Write([byte]0)
  $bw.Write([uint16]1); $bw.Write([uint16]32)
  $bw.Write([uint32]$images[$i].Length); $bw.Write([uint32]$offset)
  $offset += $images[$i].Length
}
foreach ($img in $images) { $bw.Write($img) }
[System.IO.File]::WriteAllBytes((Join-Path $Root 'windows\runner\resources\app_icon.ico'), $out.ToArray())
Write-Host "Icons written under $Root"
