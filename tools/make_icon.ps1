Add-Type -AssemblyName System.Drawing

$size = 1024
$bmp = New-Object System.Drawing.Bitmap($size, $size, [System.Drawing.Imaging.PixelFormat]::Format24bppRgb)
$g = [System.Drawing.Graphics]::FromImage($bmp)
$g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
$g.TextRenderingHint = [System.Drawing.Text.TextRenderingHint]::AntiAlias
$g.Clear([System.Drawing.Color]::FromArgb(46, 125, 50))

$margin = 64
$side = $size - 2 * $margin
$rect = New-Object System.Drawing.Rectangle($margin, $margin, $side, $side)
$radius = 180

$path = New-Object System.Drawing.Drawing2D.GraphicsPath
$path.AddArc($rect.X, $rect.Y, $radius, $radius, 180, 90)
$path.AddArc($rect.Right - $radius, $rect.Y, $radius, $radius, 270, 90)
$path.AddArc($rect.Right - $radius, $rect.Bottom - $radius, $radius, $radius, 0, 90)
$path.AddArc($rect.X, $rect.Bottom - $radius, $radius, $radius, 90, 90)
$path.CloseFigure()

$top = [System.Drawing.Color]::FromArgb(129, 199, 132)
$bottom = [System.Drawing.Color]::FromArgb(27, 94, 32)
$brush = New-Object System.Drawing.Drawing2D.LinearGradientBrush($rect, $top, $bottom, 90.0)
$g.FillPath($brush, $path)

# U+0417 U+043C U+0435 U+0439 U+043A U+0430 — kept as code points so the
# script stays ASCII and Windows PowerShell does not mangle the letters.
$text = -join (0x0417, 0x043C, 0x0435, 0x0439, 0x043A, 0x0430 | ForEach-Object { [char]$_ })
$fontSize = 200
$font = New-Object System.Drawing.Font("Arial", $fontSize, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
while ($fontSize -gt 80) {
    $measured = $g.MeasureString($text, $font)
    if ($measured.Width -le ($side - 80)) { break }
    $font.Dispose()
    $fontSize -= 8
    $font = New-Object System.Drawing.Font("Arial", $fontSize, [System.Drawing.FontStyle]::Bold, [System.Drawing.GraphicsUnit]::Pixel)
}
$sf = New-Object System.Drawing.StringFormat
$sf.Alignment = [System.Drawing.StringAlignment]::Center
$sf.LineAlignment = [System.Drawing.StringAlignment]::Center
$sf.FormatFlags = [System.Drawing.StringFormatFlags]::NoWrap
$textRect = New-Object System.Drawing.RectangleF($margin, $margin, $side, $side)
$g.DrawString($text, $font, [System.Drawing.Brushes]::White, $textRect, $sf)

$resDir = Join-Path $PSScriptRoot "..\Resources\Assets.xcassets\AppIcon.appiconset"
New-Item -ItemType Directory -Force -Path $resDir | Out-Null
$out = Join-Path $resDir "icon.png"
$bmp.Save($out, [System.Drawing.Imaging.ImageFormat]::Png)

$g.Dispose()
$bmp.Dispose()
Write-Output "icon written: $out"
