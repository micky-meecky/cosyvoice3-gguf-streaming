[CmdletBinding()]
param(
    [string]$ServerUrl = 'http://127.0.0.1:5926',
    [string]$Text = '本地模型已经开始生成这段句内流式语音。',
    [string]$Voice = 'fleurs-zh',
    [string]$Language = 'zh',
    [string]$OutputPcm = (Join-Path $PWD 'cosyvoice3-output.pcm')
)

$payload = @{
    model = 'cosyvoice3-local'
    input = $Text
    voice = $Voice
    language = $Language
    response_format = 'pcm'
    stream = $true
    spoken_disclaimer = $false
} | ConvertTo-Json -Compress

Invoke-WebRequest `
    -Uri ($ServerUrl.TrimEnd('/') + '/v1/audio/speech') `
    -Method Post `
    -ContentType 'application/json' `
    -Body $payload `
    -OutFile $OutputPcm `
    -UseBasicParsing

Write-Host "Saved raw PCM16 LE, mono, 24 kHz to $OutputPcm"
