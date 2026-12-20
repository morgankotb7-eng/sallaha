# Sallaha.Wpf.psm1 - UI v3: WPF window in a Windows 11 Settings layout (left navigation + pages) + WinForms tray icon.
# A MODULE on purpose: event-handler scriptblocks created here stay bound to this module's functions and variables.
# Rules: the UI thread never does slow work; one background worker at a time; worker <-> UI only through
# $script:Sync polled by a DispatcherTimer; the user's text and field values are never logged.
# ASCII only. The markup (Sallaha.Wpf.xaml) holds no text: every string comes from config\strings.*.json and is set
# through properties after XamlReader.Parse, so no announcement or translation can ever be parsed as XAML.
# Loop: [Dispatcher]::Run() (no System.Windows.Application object); exit = Dispatcher.InvokeShutdown().

$script:Sync = [hashtable]::Synchronized(@{ ConsentRequest = $null; ConsentAnswer = $null; Result = $null; ConsentTimeoutSeconds = 120 })
$script:Worker = $null
$script:PendingJob = $null
$script:PendingNotifyPlaybook = $null
$script:PendingTicketResult = $null
$script:PendingHowTo = $null
$script:LastResult = $null
$script:LastUserText = ''
$script:LastTopicId = ''
$script:LastPrefill = @{}
$script:ErrorStreak = 0
$script:PausedUntil = [datetime]::MinValue
$script:FirstCheck = $true
$script:Announcements = @()
$script:MyRequests = @()
$script:PasswordInfo = $null
$script:Findings = $null
$script:CheckedAt = $null
$script:Tickets = @{ Valid = $false; Topics = @{} }
$script:HowTo = @{ Valid = $false; Items = @{} }
$script:Clicks = @{}
$script:Hover = @{}   # hover look per button (see Set-SallahaIconHover)
$script:LastClick = @{}
$script:Groups = @{}
$script:Page = 'home'
$script:Busy = $false
$script:Exiting = $false
$script:Shown = $false
$script:Overlay = @{ Open = $false; Req = $null; OpenedAt = [datetime]::MinValue }
$script:R = @{}
$script:Ask = @{ TeamIds = @(''); TopicId = ''; Inputs = @{}; Result = $null; Announcement = $null; Prefill = @{}; PendingJob = $null }
$script:HelpCurrent = ''
$script:N = @{}
$script:Theme = 'light'
$script:MotionOn = $null
$script:PrevPage = ''
$script:CountState = $null
$script:CountTimer = $null
$script:HealthShown = $null
$script:PrivacyVersion = '1'
$script:Prefs = @{ PrivacyAccepted = '' }
$script:Welcome = @{ Open = $false }
$script:Version = ''
$script:Ring = ''
$script:Health = $null
$script:IsIt = $false
$script:FeedbackFor = $null
$script:FollowUpFor = $null
$script:PendingFollowUp = $null
$script:PendingQueue = $false
$script:ScheduledNote = $null
$script:UpdateStarted = $false
$script:NoCodeTemplates = @()
$script:NoCodeList = @()

$script:RequiredNames = @(
    'RootGrid','ContentRoot','BrandGlyph','BrandName','DryRunBadge','NavTrust','NavPanel','NavScroll','PageCaption',
    'NavHome','NavHomeBar','NavHomeIcon','NavHomeText','NavFix','NavFixBar','NavFixIcon','NavFixText',
    'NavAsk','NavAskBar','NavAskIcon','NavAskText','NavHelp','NavHelpBar','NavHelpIcon','NavHelpText',
    'NavActivity','NavActivityBar','NavActivityIcon','NavActivityText','PageTitle','BannerBox','BannerBar','BannerTitle','BannerText',
    'PageScroll','PageHome','HeroCard','HeroTag','HeroTagText','HeroTitle','HeroText','HeroAsOf','HeroPrimary','HeroPrimaryText','HeroCheck','HeroCheckText','HeroProgress','StatsPanel','NeedsBlock','AskSpark',
    'HomeQ','HomeQSub','HomeTicket','HomeTicketText','HomeCopy','HomeCopyText','HomeCopyNote','AskTitle','AskBoxBorder','AskBox','AskGo','AskGoText','AskHint','HomeResultHost','NeedsTitle','NeedsList','QuickTitle','QuickAll',
    'QuickAllText','QuickList','PageFix','FixIntro','FixResultHost','FixList','PageAsk','AskIntro','AskTopicsTitle','AskTopicList','AskMyReqBox','AskMyReqTitle','AskMyReqList','AskMyReqHint',
    'AskTopicTitle','AskAnn','AskAnnText','AskFields','AskTeamRow','AskTeamLabel','AskTeam','AskDescLabel','AskDesc','AskPreview','AskError','AskPrivacy','AskConfirm',
    'AskConfirmText','AskConfirmNo','AskConfirmNoText','AskConfirmYes','AskConfirmYesText','AskSend','AskSendText','AskResultHost',
    'PageHelp','HelpListView','HelpIntro','HelpSearchHint','HelpSearch','HelpList','HelpNone','HelpDetail','HelpBack','HelpBackText',
    'HelpTitle','HelpSteps','HelpActions','PageActivity','ActIntro','ActFixesNum','ActFixesLbl','ActSavedNum','ActSavedLbl',
    'ActTicketsNum','ActTicketsLbl','ActRunsTitle','ActList','ConsentOverlay','ConsentCard','ConsentCaption','ConsentTitle','ConsentText',
    'ConsentListBox','ConsentListLabel','ConsentList','ConsentFooter','ConsentNo','ConsentNoText','ConsentYes','ConsentYesText','Toast','ToastText',
    'AboutCreditInit','HomeSign','HomeSignInit','HomeSignName','HomeSignRole','WelcomeTile','WelcomeLogo','NavAbout','NavAboutBar','NavAboutIcon','NavAboutText','NavIt','NavItBar','NavItIcon','NavItText',
    'PageAbout','AboutName','AboutVersion','AboutText','AboutCreditName','AboutCreditRole','AboutPrivacyTitle','AboutPrivacyList','AboutToolsTitle','AboutActions','AboutDiagTitle','AboutDiag','AboutNote',
    'PageIt','ItIntro','ItKpis','ItFormula','ItAlerts','ItSitesTitle','ItSites','ItRepeatTitle','ItRepeat','ItIdeasTitle','ItIdeas','ItReportsTitle','ItActions','ItStatus',
    'ActQueueTitle','ActQueue','ConsentSlotsBox','ConsentSlotsLabel','ConsentSlots','ConsentLater','ConsentLaterText',
    'WelcomeOverlay','WelcomeCard','WelcomeGlyph','WelcomeStep','WelcomeTitle','WelcomeText','WelcomeList','WelcomeFoot','WelcomeCredit','WelcomeAlt','WelcomeAltText','WelcomeNext','WelcomeNextText')

$script:Pages = [ordered]@{
    home     = @{ Panel = 'PageHome';     Nav = 'NavHome';     Key = 'nav.home';     Icon = 0xE80F; Short = 'nav.short.home' }
    fix      = @{ Panel = 'PageFix';      Nav = 'NavFix';      Key = 'nav.fix';      Icon = 0xE90F; Short = 'nav.short.fix' }
    ask      = @{ Panel = 'PageAsk';      Nav = 'NavAsk';      Key = 'nav.ask';      Icon = 0xE8F2; Short = 'nav.short.ask' }
    help     = @{ Panel = 'PageHelp';     Nav = 'NavHelp';     Key = 'nav.help';     Icon = 0xE897; Short = 'nav.short.help' }
    activity = @{ Panel = 'PageActivity'; Nav = 'NavActivity'; Key = 'nav.activity'; Icon = 0xE81C; Short = 'nav.short.activity' }
    it       = @{ Panel = 'PageIt';       Nav = 'NavIt';       Key = 'nav.it';       Icon = 0xE9D9; Short = 'nav.short.it' }
    about    = @{ Panel = 'PageAbout';    Nav = 'NavAbout';    Key = 'nav.about';    Icon = 0xE946; Short = 'nav.short.about' }
}
# Fix page: groups of rows. tile keys run the vocab intent's playbook; 'pb:' rows run a playbook directly
$script:FixGroups = @(
    @{ Key = 'fix.group.apps';        Rows = @('outlook','teams','browser','sap','onedrive','pb:office.resiliency') },
    @{ Key = 'fix.group.connection';  Rows = @('network','drive','printer') },
    @{ Key = 'fix.group.performance'; Rows = @('slow','disk','pb:downloads.cleanup') },
    @{ Key = 'fix.group.mail';        Rows = @('pb:outlook.mailbox','pb:credentials.office') },
    @{ Key = 'fix.group.devices';     Rows = @('pb:devices.report','pb:updates.check') }
)
$script:Glyphs = @{ outlook = 0xE715; teams = 0xE716; onedrive = 0xE753; network = 0xE701; printer = 0xE749; disk = 0xEDA2
                    slow = 0xEC4A; browser = 0xE774; sap = 0xE713; drive = 0xE8B7; 'pb:downloads.cleanup' = 0xE896; 'pb:outlook.mailbox' = 0xE7B8; 'pb:credentials.office' = 0xE8D7; 'pb:office.resiliency' = 0xEA86; 'pb:devices.report' = 0xE772; 'pb:updates.check' = 0xE777; nocode = 0xE943
                    ok = 0xE73E; warn = 0xE7BA; info = 0xE946; error = 0xE711; checking = 0xE72C; brand = 0xE90F; step = 0xE73E
                    password = 0xE8D7; restart = 0xE7E8; spark = 0xE945 }
# icon chip colours per topic (tint, icon): the colour tells topics apart at a glance; the label still names them
$script:Chip = @{ outlook = @('#E3F0FB','#0F6CBD'); teams = @('#ECEBFA','#5B5FC7'); network = @('#E8F6FC','#1C7FA6'); browser = @('#E8F6FC','#1C7FA6')
                  printer = @('#FFF3D6','#9A6700'); slow = @('#EAF6EF','#24774E'); disk = @('#EAF6EF','#24774E'); onedrive = @('#E3F0FB','#0F6CBD')
                  sap = @('#E6EEF8','#2C6CAF'); drive = @('#EEF1F5','#4E5D75'); 'pb:downloads.cleanup' = @('#FFF3D6','#9A6700'); 'pb:outlook.mailbox' = @('#E3F0FB','#0F6CBD'); 'pb:credentials.office' = @('#E8F6FC','#1C7FA6'); 'pb:office.resiliency' = @('#ECEBFA','#5B5FC7')
                  'pb:devices.report' = @('#EEF1F5','#4E5D75'); 'pb:updates.check' = @('#EAF6EF','#24774E')
                  password = @('#E8F6FC','#1C7FA6'); restart = @('#EEF1F5','#4E5D75') }
$script:QuickTiles = @('outlook','teams','network','slow')
$script:Colors = @{ Navy = '#002D62'; Gold = '#FDB913'; Success = '#188048'; Warning = '#AA6400'; Error = '#C0282E'; Info = '#005EAA'
                    Neutral = '#58687C'; Muted = '#4E6078'; Soft = '#EBF1F9'; Card = '#FFFFFF'; NavSel = '#DAE4F0'; Hair = '#D6DFEA' }
$script:Dot = '  ' + [string][char]0x00B7 + '  '
$script:Lrm = [string][char]0x200E

function Initialize-SallahaData {
    # vocabulary, ticket topics and answers: loaded after the window is visible (or on first use, whichever comes first)
    if ($script:DataReady) { return }
    $AppRoot = $script:AppRoot; $Paths = $script:Paths
    $script:Vocab = Read-SallahaJson -Path (Join-Path $AppRoot 'config\vocab.json')
    $script:Tickets = Import-SallahaTickets -Path (Join-Path $AppRoot 'config\tickets.json')
    if (-not $script:Tickets.Valid) { Write-SallahaLog -LogDir $Paths.Logs -Event 'tickets-invalid' -Level 'error' -Data @{ errors = @($script:Tickets.Errors | Select-Object -First 5) } }
    $pbIds = @($script:Vocab.intents.Values | ForEach-Object { [string]$_['playbook'] } | Where-Object { $_ } | Sort-Object -Unique)
    $script:HowTo = Import-SallahaHowTo -Path (Join-Path $AppRoot 'config\howto.json') -Topics $script:Tickets.Topics -PlaybookIds $pbIds
    if (-not $script:HowTo.Valid) { Write-SallahaLog -LogDir $Paths.Logs -Event 'howto-invalid' -Level 'error' -Data @{ errors = @($script:HowTo.Errors | Select-Object -First 5) } }
    $script:KnownTopics = @(@($script:Vocab.intents.Keys) + $pbIds + @($script:Tickets.Topics.Keys) | Sort-Object -Unique)
    $script:DataReady = $true
}
function Use-SallahaData { if (-not $script:DataReady) { Initialize-SallahaData } }

function Set-SallahaMark([string]$Name) { if ($script:T0) { $script:Marks[$Name] = [int]((Get-Date) - $script:T0).TotalMilliseconds } }
function T([string]$Key, [object[]]$A = @()) { Get-SallahaString -Strings $script:Strings -Fallback $script:StringsEn -Key $Key -FormatArgs $A }
function L { param($Obj) if ($Obj -is [hashtable]) { if ($script:IsRtl -and $Obj['ar']) { return [string]$Obj['ar'] }; return [string]$Obj['en'] }; return [string]$Obj }
function Brush([string]$Hex, [switch]$Surface) {
    $h = $Hex
    if ($Hex -match '^#[0-9A-Fa-f]{6}$') { $h = Get-SallahaThemeColor $Hex -Theme $script:Theme -Surface:$Surface }
    elseif ($Hex -match '^#[0-9A-Fa-f]{8}$') { $h = Convert-SallahaBrandText $Hex }   # see-through colours (overlays, tags): brand map, alpha kept
    $b = (New-Object System.Windows.Media.BrushConverter).ConvertFromString($h); $b.Freeze(); return $b
}
function G([int]$Code) { return [string][char]$Code }
function Thick([double]$L, [double]$T, [double]$R, [double]$B) { return New-Object System.Windows.Thickness($L, $T, $R, $B) }

# ================================================================ motion: short, quiet, and off when Windows (or the PC) says so
# Every animation here is a one-shot of 150-600 ms that shows what changed (page, result, number). Nothing loops except the 4 px
# bar of a running fix. Motion is off when Windows animations are off (also in remote sessions), when the PC has no hardware
# rendering tier, when SALLAHA_NO_MOTION=1, or when Config.Motion is 'off'.
function Test-SallahaMotion {
    if ($null -ne $script:MotionOn) { return [bool]$script:MotionOn }
    $on = $true
    if ($env:SALLAHA_NO_MOTION -eq '1') { $on = $false }
    try { if (-not [System.Windows.SystemParameters]::ClientAreaAnimation) { $on = $false } } catch { }
    try { if (([System.Windows.Media.RenderCapability]::Tier -shr 16) -eq 0) { $on = $false } } catch { }
    try { if ([string]$script:CfgRes.Config.Motion -eq 'off') { $on = $false } } catch { }
    $script:MotionOn = $on
    return $on
}

function Start-SallahaFadeIn {
    # opacity 0 -> 1 with an optional small rise; the element keeps its normal values afterwards (FillBehavior Stop)
    param($Element, [int]$Ms = 180, [double]$Rise = 0)
    if (-not $Element -or -not (Test-SallahaMotion)) { return }
    try {
        $ease = New-Object System.Windows.Media.Animation.CubicEase; $ease.EasingMode = 'EaseOut'
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation; $a.From = 0.0; $a.To = 1.0; $a.EasingFunction = $ease
        $a.Duration = [TimeSpan]::FromMilliseconds($Ms); $a.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
        $Element.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
        if ($Rise -gt 0) {
            $tt = New-Object System.Windows.Media.TranslateTransform; $Element.RenderTransform = $tt
            $b = New-Object System.Windows.Media.Animation.DoubleAnimation; $b.From = $Rise; $b.To = 0.0; $b.EasingFunction = $ease
            $b.Duration = [TimeSpan]::FromMilliseconds($Ms); $b.FillBehavior = [System.Windows.Media.Animation.FillBehavior]::Stop
            $tt.BeginAnimation([System.Windows.Media.TranslateTransform]::YProperty, $b)
        }
    } catch { }
}

function Start-SallahaPulse {
    # a gentle opacity breathe on one small element while work is running; Stop-SallahaPulse restores it
    param($Element)
    if (-not $Element -or -not (Test-SallahaMotion)) { return }
    try {
        $a = New-Object System.Windows.Media.Animation.DoubleAnimation; $a.From = 1.0; $a.To = 0.45; $a.AutoReverse = $true
        $a.Duration = [TimeSpan]::FromMilliseconds(900); $a.RepeatBehavior = [System.Windows.Media.Animation.RepeatBehavior]::Forever
        $Element.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $a)
    } catch { }
}
function Stop-SallahaPulse { param($Element) if ($Element) { try { $Element.BeginAnimation([System.Windows.UIElement]::OpacityProperty, $null) } catch { } } }

function Start-SallahaCountUp {
    # a number counts from its old value to the new one in 600 ms; the text always ends on the real value
    param($Block, [int]$From, [int]$To, [scriptblock]$Format)
    if (-not $Block -or $From -eq $To -or -not (Test-SallahaMotion)) { return }
    try {
        if ($script:CountTimer) { $script:CountTimer.Stop() }
        $script:CountState = @{ Block = $Block; From = $From; To = $To; Format = $Format; T0 = [DateTime]::UtcNow }
        $Block.Text = [string](& $Format $From)
        $t = New-Object System.Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(30)
        $t.Add_Tick({
            try {
                $c = $script:CountState; $k = ([DateTime]::UtcNow - $c.T0).TotalMilliseconds / 600.0
                if ($k -ge 1) { $script:CountTimer.Stop(); $c.Block.Text = [string](& $c.Format $c.To); return }
                $e = 1 - [math]::Pow(1 - $k, 3)
                $c.Block.Text = [string](& $c.Format ([int][math]::Round($c.From + ($c.To - $c.From) * $e)))
            } catch { $script:CountTimer.Stop() }
        })
        $script:CountTimer = $t; $t.Start()
    } catch { }
}

# ================================================================ load / test
function Initialize-SallahaWpf {
    Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
}

function Get-SallahaWpfXaml {
    param([string]$AppRoot)
    return (Convert-SallahaThemeXaml ([System.IO.File]::ReadAllText((Join-Path $AppRoot 'ui\Sallaha.Wpf.xaml'), [System.Text.Encoding]::UTF8)))
}

function New-SallahaWpfWindow {
    # parses the window and asserts every named element exists (FindName returns $null instead of throwing)
    param([string]$AppRoot)
    $win = [System.Windows.Markup.XamlReader]::Parse((Get-SallahaWpfXaml $AppRoot))
    $names = @{}
    $missing = @()
    foreach ($n in $script:RequiredNames) { $e = $win.FindName($n); if ($null -eq $e) { $missing += $n } else { $names[$n] = $e } }
    if ($missing.Count -gt 0) { throw ('XAML is missing named elements: ' + ($missing -join ', ')) }
    return @{ Window = $win; Names = $names }
}

function Test-SallahaWpf {
    # used by Sallaha.ps1 before choosing the engine and by -SelfTest / the tests (read-only, never shows anything)
    param([Parameter(Mandatory)][string]$AppRoot, [switch]$Quick)
    Initialize-SallahaWpf
    if ($Quick) { return [bool](Test-Path -LiteralPath (Join-Path $AppRoot 'ui\Sallaha.Wpf.xaml')) }
    $w = New-SallahaWpfWindow $AppRoot
    try { $w.Window.Close() } catch { }
    return $true
}

# ================================================================ safety wrappers
function Invoke-SallahaSafe {
    # every handler body goes through here. -Private: the error may quote what the user typed, so log type + position only
    param([string]$Where, [scriptblock]$Body, [switch]$Private)
    try { & $Body }
    catch {
        $d = @{ where = $Where; type = $_.Exception.GetType().FullName; hresult = $_.Exception.HResult; at = [string]$_.InvocationInfo.PositionMessage }
        if (-not $Private) { $d.error = $_.Exception.Message; $d.stack = [string]$_.ScriptStackTrace }
        Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-error' -Level 'error' -Data $d
        try { Set-SallahaResultCard $script:Page 'error' (T 'card.title.DiagnoseError') (T 'result.DiagnoseError') } catch { }
    }
}

function Get-SallahaObjKey { param($O) return [System.Runtime.CompilerServices.RuntimeHelpers]::GetHashCode($O) }

function Add-SallahaClick {
    # WPF Button: ClickMode=Release already requires press + release on the same element (no click-through).
    # 700 ms debounce per control; -Group lets a rebuilt list forget its old buttons; -Nav keeps it enabled while busy.
    param($Control, [string]$Name, [scriptblock]$Action, [string]$Group = '', [switch]$Nav)
    $k = Get-SallahaObjKey $Control
    $script:Clicks[$k] = @{ Name = $Name; Action = $Action; Control = $Control; Nav = [bool]$Nav; Group = $Group }
    if ($Group) { if (-not $script:Groups.ContainsKey($Group)) { $script:Groups[$Group] = New-Object System.Collections.ArrayList }; [void]$script:Groups[$Group].Add($k) }
    $Control.Add_Click({ param($s, $e) Invoke-SallahaClick $s })
    if (-not $Nav -and $script:Busy -and $Name -notlike 'consent-*') { $Control.IsEnabled = $false }   # the consent card works while a fix waits for it
}

function Clear-SallahaGroup {
    param([string]$Group)
    if (-not $script:Groups.ContainsKey($Group)) { return }
    foreach ($k in $script:Groups[$Group]) { $script:Clicks.Remove($k); $script:LastClick.Remove($k) }
    $script:Groups[$Group].Clear()
}

function Invoke-SallahaClick {
    param($Control)
    $k = Get-SallahaObjKey $Control; $now = Get-Date
    if (-not $script:Clicks.ContainsKey($k)) { return }
    if ($script:LastClick.ContainsKey($k) -and ($now - $script:LastClick[$k]).TotalMilliseconds -lt 700) { return }
    $entry = $script:Clicks[$k]
    if ($script:Overlay.Open -and $entry.Name -notlike 'consent-*') { return }   # nothing behind the overlay reacts
    $script:LastClick[$k] = $now
    try { Invoke-SallahaSafe $entry.Name { & $entry.Action $Control } }
    finally { $script:LastClick[$k] = Get-Date }
}

# ================================================================ small builders (all text set as properties)
function New-SallahaText {
    param([string]$Text, [double]$Size = 14, [string]$Color = '', [switch]$Semi, [switch]$Wrap, $Margin = $null)
    $t = New-Object System.Windows.Controls.TextBlock
    $t.Text = $Text; $t.FontSize = $Size
    if ($Color) { $t.Foreground = (Brush $Color) }
    if ($Semi) { $t.FontWeight = [System.Windows.FontWeights]::SemiBold }
    if ($Wrap) { $t.TextWrapping = 'Wrap' }
    if ($Margin) { $t.Margin = $Margin }
    return $t
}

function New-SallahaIconText {
    param([int]$Code, [double]$Size = 16, [string]$Color = '#002D62')
    $t = New-Object System.Windows.Controls.TextBlock
    $t.FontFamily = $script:Win.FindResource('Icons'); $t.Text = (G $Code); $t.FontSize = $Size; $t.Foreground = (Brush $Color)
    $t.HorizontalAlignment = 'Center'; $t.VerticalAlignment = 'Center'
    return $t
}

function Set-SallahaIconHover {
    # Icon turns amber (on a navy chip) while the pointer or keyboard focus is on the button; selected/pressed look stays amber too.
    # (no GetNewClosure here: a closure loses this module's functions, so Brush was 'not found' on every hover)
    param($Button, $Chip, $Icon, [string]$NormalBg, [string]$NormalFg)
    $script:Hover[(Get-SallahaObjKey $Button)] = @{ Chip = $Chip; Icon = $Icon; Bg = $NormalBg; Fg = $NormalFg }
    $Button.Add_MouseEnter({ param($s, $e) Set-SallahaHoverLook $s $true })
    $Button.Add_MouseLeave({ param($s, $e) Set-SallahaHoverLook $s $false })
    $Button.Add_GotKeyboardFocus({ param($s, $e) Set-SallahaHoverLook $s $true })
    $Button.Add_LostKeyboardFocus({ param($s, $e) Set-SallahaHoverLook $s $false })
}

function Set-SallahaHoverLook {
    param($Button, [bool]$On)
    try {
        $h = $script:Hover[(Get-SallahaObjKey $Button)]; if (-not $h) { return }
        if ($On) { $h.Chip.Background = (Brush '#0F4680'); $h.Icon.Foreground = (Brush $script:Colors.Gold) }
        else { $h.Chip.Background = (Brush $h.Bg -Surface); $h.Icon.Foreground = (Brush $h.Fg) }
    } catch { }
}

function New-SallahaButton {
    param([string]$Text, [string]$Style = 'SecondaryBtn', $Margin = $null)
    $b = New-Object System.Windows.Controls.Button
    $b.Style = $script:Win.FindResource($Style)
    $tb = New-Object System.Windows.Controls.TextBlock; $tb.Text = $Text; $b.Content = $tb
    [System.Windows.Automation.AutomationProperties]::SetName($b, $Text)
    if ($Margin) { $b.Margin = $Margin }
    return $b
}

function New-SallahaRow {
    # Settings-style row: icon chip, title, one-line hint, trailing chevron (or a custom trailing element)
    param([int]$Glyph, [string]$Title, [string]$Hint, $Trailing = $null, [string]$IconBg = '#EBF1F9', [string]$IconFg = '#002D62')
    $b = New-Object System.Windows.Controls.Button
    $b.Style = $script:Win.FindResource('RowBtn')
    $g = New-Object System.Windows.Controls.Grid
    foreach ($w in @('Auto', '*', 'Auto')) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w); $g.ColumnDefinitions.Add($c) }
    $chip = New-Object System.Windows.Controls.Border; $chip.Width = 36; $chip.Height = 36; $chip.CornerRadius = 8; $chip.Background = (Brush $IconBg -Surface)
    $ico = (New-SallahaIconText $Glyph 16 $IconFg); $chip.Child = $ico; $chip.VerticalAlignment = 'Center'
    Set-SallahaIconHover $b $chip $ico $IconBg $IconFg
    $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = (Thick 14 0 12 0); $sp.VerticalAlignment = 'Center'
    [void]$sp.Children.Add((New-SallahaText $Title 14.5 '' -Semi -Wrap))
    if ($Hint) { [void]$sp.Children.Add((New-SallahaText $Hint 12.5 $script:Colors.Muted -Wrap (Thick 0 2 0 0))) }
    [System.Windows.Controls.Grid]::SetColumn($sp, 1)
    if (-not $Trailing) { $chev = 0xE76C; if ($script:IsRtl) { $chev = 0xE76B }; $Trailing = (New-SallahaIconText $chev 12 $script:Colors.Muted) }
    [System.Windows.Controls.Grid]::SetColumn($Trailing, 2)
    [void]$g.Children.Add($chip); [void]$g.Children.Add($sp); [void]$g.Children.Add($Trailing)
    $b.Content = $g
    [System.Windows.Automation.AutomationProperties]::SetName($b, $Title)
    return $b
}

function New-SallahaResultArea {
    # one inline result card per page (home / fix / ask), built from a static fragment
    param([string]$HostName, $Parent)
    $x = '<Border xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation" xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml" ' +
         'Visibility="Collapsed" Margin="0,16,0,0" Background="#F7FAFD" BorderBrush="#D6DFEA" BorderThickness="1" CornerRadius="6">' +
         '<Grid><Grid.ColumnDefinitions><ColumnDefinition Width="4"/><ColumnDefinition Width="*"/></Grid.ColumnDefinitions>' +
         '<Border x:Name="Bar" CornerRadius="2" Margin="0,8" Background="#005EAA"/>' +
         '<StackPanel Grid.Column="1" Margin="16,12">' +
         '<TextBlock x:Name="Title" FontSize="15" FontWeight="SemiBold" TextWrapping="Wrap"/>' +
         '<TextBlock x:Name="Text" TextWrapping="Wrap" Margin="0,4,0,0"/>' +
         '<TextBlock x:Name="Detail" FontSize="12" Foreground="#4E6078" TextWrapping="Wrap" Margin="0,6,0,0"/>' +
         '<ProgressBar x:Name="Progress" IsIndeterminate="True" Height="3" Margin="0,10,0,0" Foreground="#002D62" Background="#EBF1F9" BorderThickness="0" Visibility="Collapsed"/>' +
         '<WrapPanel x:Name="Actions" Margin="0,4,0,0"/></StackPanel></Grid></Border>'
    $root = [System.Windows.Markup.XamlReader]::Parse((Convert-SallahaThemeXaml $x))
    $Parent.Child = $root
    $script:R[$HostName] = @{ Root = $root; Bar = $root.FindName('Bar'); Title = $root.FindName('Title'); Text = $root.FindName('Text')
                              Detail = $root.FindName('Detail'); Progress = $root.FindName('Progress'); Actions = $root.FindName('Actions'); Kind = ''; LastKind = '' }
}

function Set-SallahaResultCard {
    # kind = success | info | warning | error | neutral | working ; actions = @(@{ Text; Primary; Action })
    param([string]$HostName, [string]$Kind, [string]$Title, [string]$Text = '', [string]$Detail = '', [object[]]$Actions = @())
    if (-not $script:R.ContainsKey($HostName)) { $HostName = 'home' }
    $r = $script:R[$HostName]
    if (-not $r) { return }
    $col = switch ($Kind) { 'success' { $script:Colors.Success } 'warning' { $script:Colors.Warning } 'error' { $script:Colors.Error } 'neutral' { $script:Colors.Neutral } default { $script:Colors.Info } }
    $r.Bar.Background = (Brush $col); $r.Title.Foreground = (Brush $col); $r.Kind = $Kind
    $r.Title.Text = $Title; $r.Text.Text = $Text; $r.Detail.Text = $Detail
    $r.Text.Visibility = $(if ($Text) { 'Visible' } else { 'Collapsed' }); $r.Detail.Visibility = $(if ($Detail) { 'Visible' } else { 'Collapsed' })
    $r.Progress.Visibility = $(if ($Kind -eq 'working') { 'Visible' } else { 'Collapsed' })
    Clear-SallahaGroup ('result-' + $HostName); $r.Actions.Children.Clear()
    foreach ($a in @($Actions | Where-Object { $_ })) {
        $st = 'SecondaryBtn'; if ($a.Primary) { $st = 'PrimaryBtn' }
        $b = New-SallahaButton $a.Text $st (Thick 0 10 8 0)
        $b.Tag = $a
        Add-SallahaClick $b ('result-action') { param($c) & $c.Tag.Action } -Group ('result-' + $HostName)
        [void]$r.Actions.Children.Add($b)
    }
    $wasHidden = ($r.Root.Visibility -ne 'Visible')
    $r.Root.Visibility = 'Visible'
    if ($Kind -eq 'working') { if ($r.LastKind -ne 'working') { Start-SallahaPulse $r.Bar } }
    else { if ($r.LastKind -eq 'working') { Stop-SallahaPulse $r.Bar }; if ($wasHidden -or $r.LastKind -ne $Kind) { Start-SallahaFadeIn $r.Root 220 8 } }
    $r.LastKind = $Kind
    # the card sits at the top of its page: a user who clicked a row further down must see it appear
    if ($wasHidden -or $Kind -eq 'working' -or $r.LastShownTitle -ne $Title) {
        $script:ScrollTarget = $r.Root
        if (-not $script:ScrollTimer) {
            $script:ScrollTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:ScrollTimer.Interval = [TimeSpan]::FromMilliseconds(60)
            $script:ScrollTimer.Add_Tick({ param($s, $e) $s.Stop(); try { if ($script:ScrollTarget -and $script:ScrollTarget.IsVisible) { $script:ScrollTarget.BringIntoView() } } catch { } })
        }
        $script:ScrollTimer.Stop(); $script:ScrollTimer.Start()
    }
    $r.LastShownTitle = $Title
}

function Hide-SallahaResultCard { param([string]$HostName) if ($script:R.ContainsKey($HostName)) { $script:R[$HostName].Root.Visibility = 'Collapsed'; Clear-SallahaGroup ('result-' + $HostName) } }

function Get-SallahaResultKind {
    param([string]$State)
    switch ($State) {
        'Fixed' { 'success' } 'Healthy' { 'info' } 'DryRunDone' { 'info' } 'NeedsIT' { 'warning' }
        'RolledBack' { 'error' } 'RollbackFailed' { 'error' } 'DiagnoseError' { 'error' } default { 'neutral' }
    }
}

function Show-SallahaToast {
    param([string]$Text, [string]$GoTo = '')
    $script:N.ToastText.Text = $Text; $script:ToastGoTo = $GoTo; $script:N.Toast.Visibility = 'Visible'
    $script:ToastTimer.Stop(); $script:ToastTimer.Start()
}

# ================================================================ navigation
function Show-SallahaPage {
    param([string]$Name)
    if (-not $script:Pages.Contains($Name)) { $Name = 'home' }
    $script:Page = $Name
    foreach ($k in $script:Pages.Keys) {
        $p = $script:Pages[$k]; $on = ($k -eq $Name)
        $script:N[$p.Panel].Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' })
        if ($on) {
            $script:N[$p.Nav].Background = (Brush '#0F4680'); $script:N[$p.Nav + 'Icon'].Foreground = (Brush $script:Colors.Gold)
            $script:N[$p.Nav + 'Text'].Foreground = (Brush '#FFFFFF'); $script:N[$p.Nav + 'Text'].FontWeight = [System.Windows.FontWeights]::SemiBold
        } else {
            $script:N[$p.Nav].ClearValue([System.Windows.Controls.Control]::BackgroundProperty); $script:N[$p.Nav + 'Icon'].Foreground = (Brush '#B9CCE2')
            $script:N[$p.Nav + 'Text'].Foreground = (Brush '#B9CCE2'); $script:N[$p.Nav + 'Text'].FontWeight = [System.Windows.FontWeights]::Normal
        }
    }
    $script:N.PageTitle.Text = $(if ($Name -eq 'home') { T 'home.title' } else { T $script:Pages[$Name].Key })
    $script:N.PageScroll.ScrollToTop()
    if ($script:PrevPage -ne $Name) { Start-SallahaFadeIn $script:N[$script:Pages[$Name].Panel] 160 6 }
    $script:PrevPage = $Name
    if ($Name -eq 'fix' -and $script:N.FixList.Children.Count -eq 0) { Update-SallahaFixPage }
    if ($Name -eq 'ask' -and $script:N.AskTopicList.Children.Count -eq 0) { Update-SallahaAskTopics }
    switch ($Name) {
        'home'     { Update-SallahaHome }
        'help'     { if (-not $script:HelpCurrent) { Update-SallahaHelpList } }
        'activity' { Update-SallahaActivity; Update-SallahaQueueList }
        'about'    { Update-SallahaAbout }
        'it'       { Update-SallahaIt }
        'ask'      { if (-not $script:Ask.TopicId) { Select-SallahaAskTopic (Get-SallahaDefaultTopic) } }
    }
    if ($script:N.Toast.Visibility -eq 'Visible' -and $script:ToastGoTo -eq $Name) { $script:N.Toast.Visibility = 'Collapsed' }
}

# ================================================================ busy / worker
function Set-SallahaBusy {
    param([bool]$Busy, [string]$HostName = '')
    $script:Busy = $Busy
    foreach ($e in @($script:Clicks.Values)) { if (-not $e.Nav -and $e.Name -notlike 'consent-*') { try { $e.Control.IsEnabled = -not $Busy } catch { } } }
    if ($Busy -and $HostName) { Set-SallahaResultCard $HostName 'working' (T 'card.title.working') (T 'main.working') }
    $script:Win.Cursor = $(if ($Busy) { [System.Windows.Input.Cursors]::AppStarting } else { $null })
}

function Start-SallahaWorker {
    param([hashtable]$Job)
    if (-not $Job.ContainsKey('Origin')) { $Job.Origin = 'home' }
    if (-not (Test-SallahaPrivacyOk) -and $Job.Kind -ne 'diagnostics') { return $false }   # nothing runs before the privacy notice was read once
    $Job.Lang = [string]$script:CfgRes.Config.Language
    if ($script:Worker) {
        # a background check is running: queue the user's request (one slot) instead of ignoring the click
        if ($Job.Kind -ne 'checks') { $script:PendingJob = $Job; if (-not $Job.Quiet) { Set-SallahaBusy $true $Job.Origin } }
        return $false
    }
    if ($script:DryRun) { $Job.DryRun = $true }
    if ($Job.Kind -eq 'checks') { Use-SallahaData; $Job.KnownTopics = @($script:KnownTopics) }
    $iss = [System.Management.Automation.Runspaces.InitialSessionState]::CreateDefault()
    $iss.ImportPSModule([string[]]@((Join-Path $script:AppRoot 'src\Sallaha.Core.psm1'), (Join-Path $script:AppRoot 'src\Sallaha.Platform.psm1'), (Join-Path $script:AppRoot 'src\Sallaha.Checks.psm1'), (Join-Path $script:AppRoot 'src\Sallaha.Ops.psm1')))
    $rs = [runspacefactory]::CreateRunspace($iss)
    $rs.ApartmentState = 'STA'; $rs.ThreadOptions = 'ReuseThread'
    $rs.OpenAsync()   # importing the modules takes about a second: never on the UI thread (the pump starts the job when open)
    $ps = [powershell]::Create(); $ps.Runspace = $rs
    [void]$ps.AddScript($script:WorkerScript).AddArgument($Job).AddArgument($script:Sync).AddArgument($script:AppRoot)
    $script:Sync.Result = $null
    $script:Worker = @{ PS = $ps; RS = $rs; Handle = $null; Job = $Job; Started = Get-Date }
    if ($Job.Kind -ne 'checks' -and -not $Job.Quiet) { Set-SallahaBusy $true $Job.Origin }
    if ($Job.Kind -eq 'checks') { Update-SallahaHero }
    return $true
}

function Step-SallahaWorker {
    # called by the pump: start the job once its runspace is open; a runspace that failed to open ends the job
    if (-not $script:Worker -or $script:Worker.Handle) { return }
    $st = [string]$script:Worker.RS.RunspaceStateInfo.State
    if ($st -eq 'Opened') {
        # Opened is reported while the runspace may still run its own start-up pipeline (module imports): wait until it is free
        if ([string]$script:Worker.RS.RunspaceAvailability -ne 'Available') { return }
        $script:Worker.Handle = $script:Worker.PS.BeginInvoke()
    }
    elseif ($st -eq 'Broken') { $script:Sync.Result = @{ Ok = $false; Error = 'worker runspace failed to open' }; $script:Worker.Failed = $true }
}

function Stop-SallahaWorkerObjects {
    if (-not $script:Worker) { return }
    if ($script:Worker.Handle) { try { [void]$script:Worker.PS.EndInvoke($script:Worker.Handle) } catch { } }
    try { $script:Worker.PS.Dispose(); $script:Worker.RS.Dispose() } catch { }
    $script:Worker = $null
}

function Show-SallahaBalloon {
    param([string]$Text, [string]$Icon = 'Info', [int]$Ms = 8000)
    $script:Tray.BalloonTipTitle = (T 'app.title'); $script:Tray.BalloonTipText = $Text; $script:Tray.BalloonTipIcon = $Icon
    $script:Tray.ShowBalloonTip($Ms)
}

function Get-SallahaTopicForResult {
    param($Result)
    $id = ''; if ($Result) { $id = [string]$Result.PlaybookId }
    switch -Regex ($id) {
        '^outlook\.' { 'email' } '^print\.' { 'printer-problem' } '^network\.' { 'network' } '^drives\.' { 'share-access' }
        '^(teams|onedrive|apps|sap|browser)\.' { 'software-problem' } '^(temp|downloads|updates)\.' { 'windows' } '^devices\.' { 'hardware' } default { 'other' }
    }
}

function Complete-SallahaWorker {
    $job = $script:Worker.Job
    $out = $script:Sync.Result
    $why = ''
    if (-not $out) {   # the worker stopped before it could answer: keep the reason for IT (error text of the worker only, never user text)
        try { $why = (@($script:Worker.PS.Streams.Error | Select-Object -First 2 | ForEach-Object { [string]$_ }) -join ' | ') } catch { }
        try { $why += ' | state=' + [string]$script:Worker.PS.InvocationStateInfo.State + ' ' + [string]$script:Worker.PS.InvocationStateInfo.Reason } catch { }
    }
    Stop-SallahaWorkerObjects
    if ($job.Kind -ne 'checks' -and -not $job.Quiet) { Set-SallahaBusy $false }
    $origin = [string]$job.Origin
    if (-not $out -and $why -match 'already running' -and -not $job.ContainsKey('Retried')) {
        # the background runspace was not free yet: run the same job again once (nothing ran the first time)
        Write-SallahaLog -LogDir $script:Paths.Logs -Event 'worker-retry' -Data @{ kind = [string]$job.Kind }
        $job.Retried = $true; [void](Start-SallahaWorker $job); return
    }
    if (-not $out) { Write-SallahaLog -LogDir $script:Paths.Logs -Event 'worker-nothing' -Level 'error' -Data @{ kind = [string]$job.Kind; why = $why }; $out = @{ Ok = $false; Error = 'worker returned nothing' } }
    if (-not $out.Ok) { Write-SallahaLog -LogDir $script:Paths.Logs -Event 'worker-failed' -Level 'error' -Data @{ kind = [string]$job.Kind; error = [string]$out.Error } }
    if (-not $out.Ok) {
        $script:ErrorStreak++
        if ($script:ErrorStreak -ge 5) { $script:PausedUntil = (Get-Date).AddHours(1); $script:ErrorStreak = 0 }   # crash backoff
        if ($job.Quiet) { if ($job.Kind -eq 'itstats' -or $job.Kind -eq 'report' -or $job.Kind -eq 'approve') { $script:N.ItStatus.Text = (T 'it.error' @([string]$out.Error)) } }
        elseif ($job.Kind -ne 'checks') { Set-SallahaResultCard $origin 'error' (T 'card.title.DiagnoseError') (T 'result.DiagnoseError') '' @(@{ Text = (T 'main.ticket'); Action = { Open-SallahaTicket -TopicId 'other' } }) }
        else { Update-SallahaHero }
        return
    }
    $script:ErrorStreak = 0
    if ($job.Kind -eq 'checks') {
        if ($out.ContainsKey('Requests')) { $script:MyRequests = @($out.Requests | Where-Object { $_ }); Update-SallahaMyRequests }
        if ($out.ContainsKey('Announcements')) { $script:Announcements = @($out.Announcements | Where-Object { $_ }); Update-SallahaBanner }
        if ($out.ContainsKey('Password') -and $out.Password) { $script:PasswordInfo = $out.Password }
        if ($out.ContainsKey('Findings')) { $script:Findings = @($out.Findings | Where-Object { $_ }); $script:CheckedAt = Get-Date }
        if ($out.ContainsKey('Health') -and $out.Health) { $script:Health = $out.Health }
        if ($out.ContainsKey('Ring')) { $script:Ring = [string]$out.Ring }
        if ($out.ContainsKey('NoCode')) { $old = @($script:NoCodeList | ForEach-Object { $_.Id }) -join ','; $script:NoCodeList = @($out.NoCode | Where-Object { $_ }); if ((@($script:NoCodeList | ForEach-Object { $_.Id }) -join ',') -ne $old -and $script:N.FixList.Children.Count -gt 0) { Update-SallahaFixPage } }
        if ($out.ContainsKey('Roster') -and $out.Roster) {
            $was = $script:IsIt
            $script:IsIt = (@($out.Roster.ItStaff) -contains ([string]$env:USERNAME).ToLowerInvariant())
            $script:N.NavIt.Visibility = $(if ($script:IsIt) { 'Visible' } else { 'Collapsed' })
            if ($out.Roster.Source -ne 'local') { $script:CfgRes.Config.TicketTeams = @($out.Roster.Teams); if ($script:N.AskTopicList.Children.Count -gt 0) { try { Update-SallahaAskTeams } catch { } } }
        }
        if ($out.ContainsKey('UpdatePlan') -and $out.UpdatePlan) { Start-SallahaUpdate $out.UpdatePlan }
        Update-SallahaHome
    }
    if ($out.ContainsKey('KillSwitch') -and $out.KillSwitch -and @('ticket','ticket2') -notcontains $job.Kind) {
        if ($job.Kind -ne 'checks') { Set-SallahaResultCard $origin 'neutral' (T 'card.title.Disabled') (T 'killswitch') }
        return
    }
    switch ($job.Kind) {
        'playbook' {
            $r = $out.Result; $script:LastResult = $r
            $notEnabled = ($r.State -eq 'Disabled' -and (@($r.History | Where-Object { $_.detail -eq 'not enabled in config' }).Count -gt 0))
            $text = (T ('result.' + $r.State)); if ($notEnabled) { $text = (T 'result.NotEnabled') }
            if ($r.State -eq 'Fixed') { $fname = (T ('pb.' + [string]$r.PlaybookId)); if ($fname -ne ('pb.' + [string]$r.PlaybookId)) { $text = (T 'result.Fixed.named' @($fname)) } }
            $titleKey = 'card.title.' + $r.State; if ($notEnabled) { $titleKey = 'card.title.NotEnabled' }
            $detail = ''
            if ($r.Diagnosis -and $r.Diagnosis.ContainsKey('Findings') -and $r.State -ne 'Fixed') {
                $detail = (@($r.Diagnosis.Findings | Where-Object { $_ } | ForEach-Object { $script:Lrm + [string]$_ + $script:Lrm }) -join $script:Dot)
            }
            $acts = @()
            if ($r.PlaybookId -eq 'outlook.mailbox' -and $r.Diagnosis -and $r.Diagnosis.ContainsKey('Data') -and $r.Diagnosis.Data -and
                -not $r.Diagnosis.Data.HasArchive -and [double]$r.Diagnosis.Data.StoreGB -ge 25 -and $script:Tickets.Topics.ContainsKey('email')) {
                $gb = $r.Diagnosis.Data.StoreGB
                if ($r.State -eq 'Healthy' -or $r.State -eq 'Declined') { $text = (T 'mailbox.archive.hint' @($gb)) }
                $acts += @{ Text = (T 'mailbox.archive.button'); Primary = $true; Action = [scriptblock]::Create("Open-SallahaTicket -TopicId 'email' -Description (T 'mailbox.archive.request' @('$gb'))") }
            }
            # v4.1: device and update checks offer Windows' and Office's own tools first (Sallaha installs nothing itself)
            $dd = $null; if ($r.Diagnosis -and $r.Diagnosis.ContainsKey('Data') -and $r.Diagnosis.Data -is [hashtable]) { $dd = $r.Diagnosis.Data }
            $kindOverride = $null
            if ($r.PlaybookId -eq 'devices.report' -and $r.State -eq 'NeedsIT') {
                # drivers need admin: the ready ticket comes first, Windows Update second (it may install the driver itself)
                $cnt = 0; if ($dd -and $dd.ContainsKey('Count')) { $cnt = [int]$dd['Count'] }
                $titleKey = 'card.title.devices'; $text = (T 'devices.found' @($cnt))
                if ($dd -and $dd['Replug']) { $text += ' ' + (T 'devices.replug') }
                $acts += @{ Text = (T 'main.ticket'); Primary = $true; Action = { Open-SallahaTicket -TopicId (Get-SallahaTopicForResult $script:LastResult) -Result $script:LastResult } }
                $acts += @{ Text = (T 'btn.windowsupdate'); Action = { Start-SallahaLaunch 'windowsupdate' } }
            }
            elseif ($r.PlaybookId -eq 'devices.report' -and $r.State -eq 'Healthy') {
                $titleKey = 'card.title.devices.ok'; $text = (T 'devices.none'); $detail = ''
                $acts += @{ Text = (T 'main.ticket'); Action = { Open-SallahaTicket -TopicId 'hardware' -Result $script:LastResult } }
            }
            elseif ($r.PlaybookId -eq 'updates.check' -and $r.State -eq 'Healthy') {
                $pending = [bool]($dd -and $dd['RestartPending'])
                $titleKey = $(if ($pending) { 'card.title.updates.restart' } else { 'card.title.updates.ok' })
                $text = (T $(if ($pending) { 'updates.restart' } else { 'updates.none' })); if ($pending) { $kindOverride = 'warning' }
                if ($dd -and $dd['OfficeC2R'] -and -not $dd['OfficeManaged']) { $acts += @{ Text = (T 'btn.officeupdate'); Primary = $true; Action = { Start-SallahaLaunch 'officeupdate' } } }
                $acts += @{ Text = (T 'btn.windowsupdate'); Action = { Start-SallahaLaunch 'windowsupdate' } }
            }
            elseif ($r.Escalate -or $r.State -eq 'Healthy' -or $notEnabled -or @('RolledBack','RollbackFailed','DiagnoseError','NeedsIT') -contains $r.State) {
                $acts += @{ Text = (T 'main.ticket'); Action = { Open-SallahaTicket -TopicId (Get-SallahaTopicForResult $script:LastResult) -Result $script:LastResult } }
            }
            if ($r.State -eq 'Fixed') { $acts = @(Get-SallahaFixedActions $r) + @($acts) }
            if ($r.State -eq 'Declined' -and $script:ScheduledNote -and $script:ScheduledNote.PlaybookId -eq $r.PlaybookId) {
                $titleKey = 'card.title.scheduled'; $text = (T 'schedule.done' @($script:ScheduledNote.At.ToString('ddd HH:mm', [Globalization.CultureInfo]::InvariantCulture))); $script:ScheduledNote = $null
            }
            $ck = Get-SallahaResultKind $r.State; if ($kindOverride) { $ck = $kindOverride }
            Set-SallahaResultCard $origin $ck (T $titleKey) $text $detail $acts
            if ($r.State -eq 'Fixed') { Show-SallahaBalloon (T 'result.Fixed'); if ($script:Page -eq 'activity') { Update-SallahaActivity } }
            if ($origin -ne $script:Page -and $script:Pages.Contains($origin)) { Show-SallahaToast (T 'ui.resultReady' @((T $script:Pages[$origin].Key))) $origin }
        }
        'undo' {
            if ($out.Undone) { Set-SallahaResultCard $origin 'info' (T 'undo.done.title') (T 'undo.done') } else { Set-SallahaResultCard $origin 'error' (T 'undo.fail.title') (T 'undo.fail') '' @(@{ Text = (T 'undo.retry'); Primary = $true; Action = { Start-SallahaUndo } }, @{ Text = (T 'main.ticket'); Action = { Open-SallahaTicket -TopicId (Get-SallahaTopicForResult $script:FeedbackFor) -Result $script:FeedbackFor } }) }
            if ($script:Page -eq 'activity') { Update-SallahaActivity }
        }
        'diagnostics' { Show-SallahaDiagnostics $out.Snapshot -Origin $origin }
        'itstats' { Show-SallahaItStats $out.Summary ([int]$job.Days) }
        'report' {
            $script:N.ItStatus.Text = (T $(if ($out.Pdf) { 'it.report.pdf' } else { 'it.report.html' }) @([string]$out.File))
            if (-not $job.NoOpen) { try { if ($out.File -and (Test-Path -LiteralPath $out.File)) { Start-Process -FilePath ([string]$out.File) } } catch { } }
        }
        'approve' { $script:N.ItStatus.Text = (T 'it.approved' @([string]$out.Approved)) }
        'feedback' { }
        'checks' {
            foreach ($n in @($out.Notifications)) {
                if (-not $n) { continue }
                if ($n.ContainsKey('FollowUp') -and $n.FollowUp) {
                    $script:PendingFollowUp = $n.FollowUp; $script:PendingNotifyPlaybook = $null; $script:PendingTicketResult = $null; $script:PendingHowTo = $null; $script:PendingQueue = $false
                    Show-SallahaBalloon ((T 'notify.followup' @((T ('pb.' + [string]$n.FollowUp.PlaybookId)))) + "`r`n" + (T 'notify.click')) 'Info' 10000
                    break
                }
                if ($n.MessageKey -eq 'notify.queue') {
                    $script:PendingQueue = $true; $script:PendingFollowUp = $null; $script:PendingNotifyPlaybook = $null; $script:PendingTicketResult = $null; $script:PendingHowTo = $null
                    Show-SallahaBalloon ((T 'notify.queue' @($n.Args)) + "`r`n" + (T 'notify.click')) 'Info' 10000
                    break
                }
                $script:PendingFollowUp = $null; $script:PendingQueue = $false
                $args2 = @($n.Args | ForEach-Object { if ([string]$_ -like 'pb.*' -or [string]$_ -like 'device.kind.*') { T ([string]$_) } else { $_ } })
                $script:PendingNotifyPlaybook = $n.PlaybookId
                $script:PendingTicketResult = $null; if ($n.ContainsKey('Result') -and [string]$n.PlaybookId -ne 'devices.report') { $script:PendingTicketResult = $n.Result }
                $script:PendingHowTo = $null; if ($n.MessageKey -eq 'notify.password') { $script:PendingHowTo = 'change-password' }
                $txt = (T $n.MessageKey $args2)
                if ($n.PlaybookId -or $script:PendingTicketResult) { $txt += "`r`n" + (T 'notify.click') }
                elseif ($script:PendingHowTo) { $txt += "`r`n" + (T 'notify.click.howto') }
                Show-SallahaBalloon $txt 'Info' 10000
                break   # one balloon per cycle
            }
        }
        'launch' {
            if ($out.Launched) {
                $lk = 'launch.' + [string]$out.Target + '.done'
                Set-SallahaResultCard $origin 'success' (T ('card.title.launch.' + [string]$out.Target)) (T $lk)
            } elseif ($out.ContainsKey('Blocked') -and $out.Blocked) {
                Set-SallahaResultCard $origin 'neutral' (T 'card.title.launch.fail') (T $(if ([string]$out.BlockReason -eq 'dryrun') { 'launch.blocked.dryrun' } else { 'launch.blocked' }))
            } else {
                Set-SallahaResultCard $origin 'warning' (T 'card.title.launch.fail') (T 'launch.fail') '' @(@{ Text = (T 'main.ticket'); Action = { Open-SallahaTicket -TopicId 'windows' -Result $null } })
            }
        }
        'ticket' {
            if ($out.ContainsKey('Requests')) { $script:MyRequests = @($out.Requests | Where-Object { $_ }); Update-SallahaMyRequests }
            $refd = ''; if ($out.ContainsKey('RequestRef') -and $out.RequestRef) { $refd = (T 'request.ref.detail' @([string]$out.RequestRef)) }
            switch ($out.Ticket) {
                'none'    { Set-SallahaResultCard $origin 'warning' (T 'card.title.ticket') (T 'ticket.none') }
                'portal'  { Set-SallahaResultCard $origin 'info' (T 'card.title.almost.portal') (T $(if ($out.Copied) { 'ticket2.portal' } else { 'ticket2.portal.nocopy' })) $refd; Show-SallahaBalloon (T 'card.title.almost.portal') }
                'mailto'  { Set-SallahaResultCard $origin 'info' (T 'card.title.ready.send') (T 'ticket.mailto') $refd }
                default   { Set-SallahaResultCard $origin 'info' (T 'card.title.ready.send') (T 'ticket.done') $refd }
            }
        }
        'ticket2' {
            if ($out.ContainsKey('Requests')) { $script:MyRequests = @($out.Requests | Where-Object { $_ }); Update-SallahaMyRequests }
            $refd = ''; if ($out.ContainsKey('RequestRef') -and $out.RequestRef) { $refd = (T 'request.ref.detail' @([string]$out.RequestRef)) }
            # "Done" only when something really happened: sent, or the portal opened with the request copied
            switch ($out.Ticket) {
                'sent'    { Set-SallahaResultCard $origin 'success' (T 'card.title.done.sent') (T 'ticket2.sent') $refd; Show-SallahaBalloon (T 'card.title.done.sent') }
                'outlook' { Set-SallahaResultCard $origin 'info' (T 'card.title.ready.send') (T 'ticket2.review') $refd }
                'portal'  { Set-SallahaResultCard $origin 'info' (T 'card.title.almost.portal') (T $(if ($out.Copied) { 'ticket2.portal' } else { 'ticket2.portal.nocopy' })) $refd; Show-SallahaBalloon (T 'card.title.almost.portal') }
                'queued'  { Set-SallahaResultCard $origin 'warning' (T 'card.title.queued') (T 'ticket2.queued') }
                'none'    { Set-SallahaResultCard $origin 'warning' (T 'card.title.ticket') (T 'ticket.none') }
                default   { Set-SallahaResultCard $origin 'info' (T 'card.title.ready.send') (T 'ticket.mailto') $refd }
            }
            if ($script:Page -eq 'activity') { Update-SallahaActivity }
        }
    }
}

# ================================================================ consent overlay (state machine)
function Open-SallahaConsent {
    param([hashtable]$Req)
    Show-SallahaMain   # a hidden window must never swallow a consent request
    $n = $script:N
    $n.ConsentCaption.Text = (T 'consent.caption'); $n.ConsentTitle.Text = (T $Req.TitleKey); $n.ConsentText.Text = (T $Req.MessageKey $Req.Args)
    $list = @(); if ($Req.ContainsKey('List')) { $list = @($Req.List | Where-Object { $_ }) }
    if ($list.Count -gt 0) { $n.ConsentList.Text = ($list -join "`r`n"); $n.ConsentListLabel.Text = (T 'consent.list'); $n.ConsentListBox.Visibility = 'Visible' }
    else { $n.ConsentList.Text = ''; $n.ConsentListBox.Visibility = 'Collapsed' }
    $fk = 'consent.footer'; if ($Req.ContainsKey('FooterKey') -and $Req.FooterKey) { $fk = [string]$Req.FooterKey }
    $n.ConsentFooter.Text = (T $fk)
    $n.ConsentSlotsBox.Visibility = 'Collapsed'; $n.ConsentSlots.Children.Clear()
    $canLater = ($Req.ContainsKey('CanSchedule') -and $Req.CanSchedule)
    $n.ConsentLater.Visibility = $(if ($canLater) { 'Visible' } else { 'Collapsed' }); $n.ConsentLaterText.Text = (T 'schedule.later')
    $script:Overlay = @{ Open = $true; Req = $Req; OpenedAt = Get-Date }
    $n.ConsentNo.IsDefault = $true; $n.ConsentNo.IsCancel = $true; $n.ConsentYes.IsDefault = $false   # Enter / Esc = the safe answer
    $n.ContentRoot.IsEnabled = $false   # Tab / clicks / screen readers cannot reach what is behind the overlay
    $n.ConsentOverlay.Visibility = 'Visible'; Start-SallahaFadeIn $n.ConsentCard 200 10
    [void]$script:Win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Input, [Action]{ [void]$script:N.ConsentNo.Focus() })
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-consent' -Data @{ playbook = [string]$Req.PlaybookId; shown = $true; files = $list.Count }
}

function Close-SallahaConsent {
    $script:Overlay = @{ Open = $false; Req = $null; OpenedAt = [datetime]::MinValue }
    $script:N.ConsentOverlay.Visibility = 'Collapsed'
    $script:N.ConsentNo.IsDefault = $false; $script:N.ConsentNo.IsCancel = $false   # Enter on the pages must never reach a hidden button
    $script:N.ContentRoot.IsEnabled = $true
}

function Submit-SallahaConsent {
    # the answer is written only for the request that is on screen; a request the worker already timed out is left alone
    param([string]$Answer, [string]$Via = 'button')
    if (-not $script:Overlay.Open) { return }
    if ($Answer -eq 'yes' -and ((Get-Date) - $script:Overlay.OpenedAt).TotalMilliseconds -lt 400) { return }   # a click meant for the page below
    $req = $script:Overlay.Req
    if ([object]::ReferenceEquals($script:Sync.ConsentRequest, $req)) { $script:Sync.ConsentAnswer = $Answer }
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-consent' -Data @{ playbook = [string]$req.PlaybookId; answer = $Answer; via = $Via }
    Close-SallahaConsent
}

# ================================================================ Home
function Get-SallahaFacts {
    $cfg = $script:CfgRes.Config
    $f = @{ FreeGb = $null; DiskWarn = $false; RestartDays = $null; Online = $true }
    try {
        $d = New-Object System.IO.DriveInfo ($env:SystemDrive.TrimEnd(':'))
        $f.FreeGb = [math]::Round($d.AvailableFreeSpace / 1GB, 0); $pct = [math]::Round(100.0 * $d.AvailableFreeSpace / [double]$d.TotalSize, 0)
        $f.DiskWarn = ($pct -lt [int]$cfg.DiskFreePercentWarn -or $f.FreeGb -lt [int]$cfg.DiskFreeGBWarn)
    } catch { }
    # last restart comes from the uptime check (CIM, already run by the worker): no extra WMI call on the UI thread
    $u = @($script:Findings | Where-Object { $_ -and $_.Check -eq 'uptime' -and $_.Detail -match 'uptime days: ([0-9.]+)' }) | Select-Object -First 1
    if ($u -and $u.Detail -match 'uptime days: ([0-9.]+)') { $f.RestartDays = [math]::Floor([double]::Parse($Matches[1], [Globalization.CultureInfo]::InvariantCulture)) }
    try { $f.Online = [System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable() } catch { }
    return $f
}

function Get-SallahaNeeds {
    # rows for "Needs attention": the last check's findings + password + local disk/network reads
    Use-SallahaData
    $cfg = $script:CfgRes.Config
    $rows = @(); $seen = @{}
    foreach ($f in @($script:Findings | Where-Object { $_ -and $_.Problem -and $_.Check -ne 'password' })) {
        if ($seen.ContainsKey($f.Check)) { continue }; $seen[$f.Check] = $true
        $a = @(); if ($f.Check -eq 'uptime') { $a = @(($f.Detail -replace '[^0-9.]', '')) } elseif ($f.Check -eq 'network') { $a = @(($f.Detail -replace '^unreachable: ', '')) } elseif ($f.Check -eq 'devices') { $a = @([string]$f.Detail) }
        $title = (T ('need.' + $f.Check)); if ($title -eq ('need.' + $f.Check)) { $title = (T 'need.other') }
        $pb = [string]$f.Playbook; $enabled = ($pb -and @($cfg.EnabledFixes) -contains $pb)
        $act = $null
        if ($enabled) { $txt = (T 'act.fix'); if ($f.Check -eq 'disk') { $txt = (T 'act.cleanup') } elseif ($f.Check -eq 'devices') { $txt = (T 'act.devices') } elseif ($f.Check -eq 'restart') { $txt = (T 'act.updates') }; $act = @{ Text = $txt; Kind = 'playbook'; Arg = $pb } }
        elseif ($f.Check -eq 'uptime' -or $f.Check -eq 'restart') { $act = $null }
        else { $tid = switch ($f.Check) { 'network' { 'network' } 'printer' { 'printer-problem' } 'devices' { 'hardware' } default { 'other' } }; $act = @{ Text = (T 'act.askit'); Kind = 'ticket'; Arg = $tid } }
        $rtext = (T $f.MessageKey $a); if ($f.Check -eq 'devices') { $rtext = (T 'devices.row' $a) }
        $rows += @{ Id = $f.Check; Title = $title; Text = $rtext; Action = $act }
    }
    $p = $script:PasswordInfo
    if ($p -and ($p.MustChange -or [double]$p.Days -le [int]$cfg.ExpiryWarnDays)) {
        $act = $null; if ($script:HowTo.Items.ContainsKey('change-password')) { $act = @{ Text = (T 'act.howto'); Kind = 'howto'; Arg = 'change-password' } }
        $rows += @{ Id = 'password'; Title = (T 'need.password'); Text = (T 'notify.password' @([math]::Max(0, [math]::Floor([double]$p.Days)))); Action = $act }
    }
    return ,$rows
}

function New-SallahaStatCard {
    # one compact fact row inside the navy band: status dot, muted label, bold value (dot is green / gold / grey)
    param([string]$ChipKey, [int]$Glyph, [string]$Label, [string]$Value, [bool]$Warn, [bool]$Known = $true)
    $row = New-Object System.Windows.Controls.StackPanel; $row.Orientation = 'Horizontal'; $row.Margin = (Thick 0 3 0 3)
    $dot = New-Object System.Windows.Shapes.Ellipse; $dot.Width = 8; $dot.Height = 8; $dot.VerticalAlignment = 'Center'
    $dot.Fill = (Brush $(if (-not $Known) { '#7A8BA3' } elseif ($Warn) { '#FF7A45' } else { '#6FD39A' }))
    [void]$row.Children.Add($dot)
    $l = New-SallahaText $Label 12 '#9DB6D3'; $l.Margin = (Thick 8 0 8 0); $l.VerticalAlignment = 'Center'; [void]$row.Children.Add($l)
    $v = New-SallahaText $Value 14 '#FFFFFF' -Semi; $v.VerticalAlignment = 'Center'; [void]$row.Children.Add($v)
    return $row
}

function Update-SallahaStats {
    $n = $script:N; $n.StatsPanel.Children.Clear()
    $cfg = $script:CfgRes.Config; $f = Get-SallahaFacts; $p = $script:PasswordInfo
    if ($p) {
        $warn = ($p.MustChange -or [double]$p.Days -le [int]$cfg.ExpiryWarnDays)
        $val = $(if ($p.MustChange -or [double]$p.Days -le 0) { T 'stat.password.now' } else { T 'stat.password.value' @([math]::Floor([double]$p.Days)) })
        [void]$n.StatsPanel.Children.Add((New-SallahaStatCard 'password' $script:Glyphs.password (T 'stat.password') $val $warn))
    } else {
        $pv = $(if ($null -eq $script:CheckedAt) { T 'stat.wait' } else { T 'stat.na' })   # e.g. no domain password data on this PC: say so, no fake OK
        [void]$n.StatsPanel.Children.Add((New-SallahaStatCard 'password' $script:Glyphs.password (T 'stat.password') $pv $false $false))
    }
    $dv = (T 'stat.na'); if ($null -ne $f.FreeGb) { $dv = (T 'stat.disk.value' @($f.FreeGb)) }
    [void]$n.StatsPanel.Children.Add((New-SallahaStatCard 'disk' $script:Glyphs.disk (T 'stat.disk') $dv $f.DiskWarn ($null -ne $f.FreeGb)))
    $upWarn = (@($script:Findings | Where-Object { $_ -and $_.Problem -and $_.Check -eq 'uptime' }).Count -gt 0)
    $rv = $(if ($null -eq $script:CheckedAt) { T 'stat.wait' } else { T 'stat.na' }); if ($null -ne $f.RestartDays) { $rv = $(if ($f.RestartDays -lt 1) { T 'stat.restart.today' } elseif ($f.RestartDays -eq 1) { T 'stat.restart.one' } elseif ($f.RestartDays -eq 2) { T 'stat.restart.two' } else { T 'stat.restart.value' @($f.RestartDays) }) }
    [void]$n.StatsPanel.Children.Add((New-SallahaStatCard 'restart' $script:Glyphs.restart (T 'stat.restart') $rv $upWarn ($null -ne $f.RestartDays)))
    $hv = $(if ($null -eq $script:CheckedAt) { T 'stat.wait' } else { T 'stat.na' }); $hw = $false
    if ($script:Health) { $hv = (T 'stat.health.value' @($script:Health.Score)); $hw = ([int]$script:Health.Score -lt 80) }
    $hc = (New-SallahaStatCard 'health' 0xE95E (T 'stat.health') $hv $hw ($null -ne $script:Health))
    if ($script:Health) {
        # say why the score is below 100 (hover), so a healthy PC at 85 is not a mystery
        $its = @($script:Health.Items | Where-Object { $_ })
        if ($its.Count -eq 0) { $tip = (T 'stat.health.full') }
        else { $tip = (T 'stat.health.tip'); foreach ($i in $its) { $tip += ("`n-" + [string]$i.Points + '   ' + (T ([string]$i.Key))) } }
        $hc.ToolTip = $tip; $hc.Background = [System.Windows.Media.Brushes]::Transparent
    }
    [void]$n.StatsPanel.Children.Add($hc)
    if ($script:Health) {
        $to = [int]$script:Health.Score; $from = $(if ($null -eq $script:HealthShown) { 0 } else { [int]$script:HealthShown })
        $script:HealthShown = $to
        Start-SallahaCountUp $hc.Children[2] $from $to { param($v) T 'stat.health.value' @($v) }
    }
}

function Set-SallahaHeroTag {
    param([string]$Key, [string]$Bg, [string]$Fg)
    $script:N.HeroTagText.Text = (T $Key); $script:N.HeroTag.Background = (Brush $Bg -Surface); $script:N.HeroTagText.Foreground = (Brush $Fg)
}

function Update-SallahaHero {
    # the navy hero card: the one thing to look at. Four states: not checked / checking / all good / needs attention
    $n = $script:N; if (-not $n.HeroTitle) { return }
    $checking = ($script:Worker -and $script:Worker.Job.Kind -eq 'checks')
    $n.HeroProgress.Visibility = $(if ($checking) { 'Visible' } else { 'Collapsed' })
    $script:HeroAction = $null
    if ($null -eq $script:CheckedAt) {
        if ($checking) { Set-SallahaHeroTag 'tag.checking' '#3333B5E5' '#8FD8F5'; $n.HeroTitle.Text = (T 'home.hero.checking') }
        else { Set-SallahaHeroTag 'tag.notChecked' '#3333B5E5' '#8FD8F5'; $n.HeroTitle.Text = (T 'home.hero.letscheck'); $script:HeroAction = @{ Kind = 'check'; Text = (T 'home.checkNow') } }
        $n.HeroText.Text = (T 'home.hero.notChecked.sub' @([int]$script:CfgRes.Config.CheckIntervalMinutes)); $n.HeroAsOf.Text = ''
    } else {
        $rows = Get-SallahaNeeds
        $n.HeroAsOf.Text = (T 'home.asof' @($script:CheckedAt.ToString('HH:mm', [Globalization.CultureInfo]::InvariantCulture)))
        if ($rows.Count -eq 0) {
            Set-SallahaHeroTag 'tag.ok' '#333FA672' '#8EDDB3'; $n.HeroTitle.Text = (T 'home.hero.ok'); $n.HeroText.Text = (T 'home.hero.ok.sub')
        } else {
            Set-SallahaHeroTag 'tag.attention' '#2EFF7A45' '#FF9A66'
            $first = $rows[0]
            $n.HeroTitle.Text = $(if ($rows.Count -eq 1) { $first.Title } else { T 'home.hero.attentionN' @($rows.Count) })
            $n.HeroText.Text = $first.Text
            if ($first.Action) {
                $txt = switch ($first.Action.Kind) { 'playbook' { if ($first.Id -eq 'disk') { T 'act.cleanup' } elseif ($first.Id -eq 'devices') { T 'act.devices' } elseif ($first.Id -eq 'restart') { T 'act.updates' } else { T 'act.fixNow' } } 'howto' { T 'act.showHow' } default { T 'act.askit' } }
                $script:HeroAction = @{ Kind = $first.Action.Kind; Arg = $first.Action.Arg; Text = $txt }
            }
        }
    }
    if ($script:HeroAction) { $n.HeroPrimaryText.Text = $script:HeroAction.Text; $n.HeroPrimary.Visibility = 'Visible' } else { $n.HeroPrimary.Visibility = 'Collapsed' }
    $n.HeroCheck.Visibility = $(if ($script:HeroAction -and $script:HeroAction.Kind -eq 'check') { 'Collapsed' } else { 'Visible' })
    $n.HeroCheck.IsEnabled = -not $checking -and -not $script:Busy
    $n.HeroPrimary.IsEnabled = -not $checking -and -not $script:Busy
    Update-SallahaStats
}

function Invoke-SallahaHeroAction {
    $a = $script:HeroAction; if (-not $a) { return }
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-needs' -Data @{ kind = $a.Kind; arg = [string]$a.Arg; from = 'hero' }
    switch ($a.Kind) {
        'check'    { [void](Start-SallahaWorker @{ Kind = 'checks'; Housekeeping = $false; Origin = 'home' }) }
        'playbook' { $script:LastUserText = ''; Invoke-SallahaPlaybookUI $a.Arg 'home' }
        'howto'    { Show-SallahaSteps $a.Arg }
        'ticket'   { Open-SallahaTicket -TopicId $a.Arg -Description '' -Result $null }
    }
}

function Update-SallahaQuick {
    $n = $script:N; Clear-SallahaGroup 'quick'; $n.QuickList.Children.Clear()
    $rtl = ($script:Win.FlowDirection -eq 'RightToLeft'); $qi = 0
    foreach ($q in $script:QuickTiles) {
        $b = New-Object System.Windows.Controls.Button; $b.Style = $script:Win.FindResource('RowBtn'); $b.Padding = (Thick 16 14 16 14); $b.Margin = (Thick 0); $b.BorderThickness = (Thick 0)
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
        $ic0 = New-SallahaIconText $script:Glyphs[$q] 22 '#002D62'; $ic0.VerticalAlignment = 'Center'
        $ic = New-Object System.Windows.Controls.Border; $ic.Width = 40; $ic.Height = 40; $ic.CornerRadius = 10; $ic.Background = (Brush '#EBF1F9' -Surface); $ic.Child = $ic0; $ic.VerticalAlignment = 'Center'
        Set-SallahaIconHover $b $ic $ic0 '#EBF1F9' '#002D62'
        $tx = New-Object System.Windows.Controls.StackPanel; $tx.Margin = (Thick 12 0 0 0); $tx.VerticalAlignment = 'Center'
        $lbl = New-SallahaText (T ('tile.' + $q)) 14.5 '' -Semi; $lbl.TextTrimming = 'CharacterEllipsis'
        $sub = New-SallahaText (T ('tile.' + $q + '.sub')) 12 $script:Colors.Muted; $sub.TextWrapping = 'Wrap'
        [void]$tx.Children.Add($lbl); [void]$tx.Children.Add($sub)
        [void]$sp.Children.Add($ic); [void]$sp.Children.Add($tx); $b.Content = $sp; $b.Tag = $q
        [System.Windows.Automation.AutomationProperties]::SetName($b, (T ('tile.' + $q)))
        Add-SallahaClick $b 'quick' { param($c) Use-SallahaData; $i = [string]$c.Tag
            Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-tile' -Data @{ tile = $i; from = 'home' }
            if ($script:Vocab.intents.ContainsKey($i)) { $script:LastUserText = ''; Invoke-SallahaPlaybookUI ([string]$script:Vocab.intents[$i].playbook) 'home' } } -Group 'quick'
        $w = New-Object System.Windows.Controls.Border; $w.BorderBrush = (Brush '#E3EAF3' -Surface); $w.Child = $b
        if ($qi -gt 0) { $w.BorderThickness = $(if ($rtl) { (Thick 0 0 1 0) } else { (Thick 1 0 0 0) }) }
        $qi++; [void]$n.QuickList.Children.Add($w)
    }
}

function Update-SallahaNeeds {
    # the hero shows the first problem; this list appears only when there are two or more
    $n = $script:N
    Clear-SallahaGroup 'needs'; $n.NeedsList.Children.Clear(); $n.NeedsBlock.Visibility = 'Collapsed'
    if ($null -eq $script:CheckedAt) { return }
    $rows = Get-SallahaNeeds
    if ($rows.Count -lt 2) { return }
    $n.NeedsBlock.Visibility = 'Visible'
    foreach ($r in $rows) {
        $card = New-Object System.Windows.Controls.Border; $card.Style = $script:Win.FindResource('CardBox'); $card.Padding = (Thick 16 12 16 12); $card.Margin = (Thick 0 0 0 4)
        $g = New-Object System.Windows.Controls.Grid
        foreach ($w in @('Auto', '*', 'Auto')) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w); $g.ColumnDefinitions.Add($c) }
        $chip = New-Object System.Windows.Controls.Border; $chip.Width = 36; $chip.Height = 36; $chip.CornerRadius = 18; $chip.Background = (Brush '#FFF3D6' -Surface)
        $chip.Child = (New-SallahaIconText $script:Glyphs.warn 15 $script:Colors.Warning); $chip.VerticalAlignment = 'Center'
        $sp = New-Object System.Windows.Controls.StackPanel; $sp.Margin = (Thick 14 0 12 0); $sp.VerticalAlignment = 'Center'
        [void]$sp.Children.Add((New-SallahaText $r.Title 14.5 '' -Semi -Wrap)); [void]$sp.Children.Add((New-SallahaText $r.Text 12.5 $script:Colors.Muted -Wrap (Thick 0 2 0 0)))
        [System.Windows.Controls.Grid]::SetColumn($sp, 1); [void]$g.Children.Add($chip); [void]$g.Children.Add($sp)
        if ($r.Action) {
            $b = New-SallahaButton $r.Action.Text 'SecondaryBtn'; $b.VerticalAlignment = 'Center'; $b.Tag = $r.Action
            Add-SallahaClick $b 'needs-action' { param($c) $a = $c.Tag
                Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-needs' -Data @{ kind = $a.Kind; arg = $a.Arg }
                switch ($a.Kind) { 'playbook' { $script:LastUserText = ''; Invoke-SallahaPlaybookUI $a.Arg 'home' } 'howto' { Show-SallahaSteps $a.Arg } 'ticket' { Open-SallahaTicket -TopicId $a.Arg -Description '' -Result $null } } } -Group 'needs'
            [System.Windows.Controls.Grid]::SetColumn($b, 2); [void]$g.Children.Add($b)
        }
        $card.Child = $g; [void]$n.NeedsList.Children.Add($card)
    }
}

function Read-SallahaLogFile {
    # parses one log file once; kept until the file changes (size or time). Only run ids, playbook ids and states.
    param($File)
    $key = $File.FullName
    if (-not $script:LogCache) { $script:LogCache = @{} }
    $c = $script:LogCache[$key]
    if ($c -and $c.Len -eq $File.Length -and $c.Time -eq $File.LastWriteTimeUtc) { return $c }
    $final = @('Fixed','DryRunDone','Healthy','NeedsIT','RolledBack','RollbackFailed','Declined','NotApplicable','DiagnoseError')
    $runs = @{}; $tickets = 0
    try { $lines = [System.IO.File]::ReadAllLines($key) } catch { $lines = @() }
    foreach ($line in $lines) {
        if ($line.Contains('"event":"ticket2"') -or $line.Contains('"event":"ticket"')) { $tickets++; continue }
        if (-not $line.Contains('"event":"transition"')) { continue }
        # each field on its own (hashtable key order in the JSON is not fixed); quotes inside values are escaped
        $to = [regex]::Match($line, '"to":"([A-Za-z]+)"').Groups[1].Value
        $id = [regex]::Match($line, '"runId":"([^"]+)"').Groups[1].Value
        $pb = [regex]::Match($line, '"playbook":"([^"]+)"').Groups[1].Value
        $ts = [regex]::Match($line, '^\{"ts":"([^"]+)"').Groups[1].Value
        if (-not $id -or -not $ts) { continue }
        if ($final -notcontains $to) { continue }
        $t = $null; try { $t = [datetime]::Parse($ts, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind) } catch { continue }
        $runs[$id] = @{ Playbook = $pb; State = $to; Time = $t }
    }
    $c = @{ Len = $File.Length; Time = $File.LastWriteTimeUtc; Runs = $runs; Tickets = $tickets }
    $script:LogCache[$key] = $c
    return $c
}

function Get-SallahaActivity {
    # local logs only (last 30 days): finished playbook runs (last transition per run) and tickets. Read-only.
    $cut = (Get-Date).AddDays(-30); $runs = @{}; $tickets = 0
    foreach ($lf in @(Get-ChildItem -LiteralPath $script:Paths.Logs -Filter 'sallaha-*.jsonl' -ErrorAction SilentlyContinue | Where-Object { $_.LastWriteTime -ge $cut } | Sort-Object Name)) {
        $c = Read-SallahaLogFile $lf
        $tickets += $c.Tickets
        foreach ($k in $c.Runs.Keys) { if ($c.Runs[$k].Time -ge $cut) { $runs[$k] = $c.Runs[$k] } }
    }
    $list = @($runs.Values | Sort-Object { $_.Time } -Descending)
    $fixes = @($list | Where-Object { $_.State -eq 'Fixed' }).Count
    return @{ Runs = $list; Fixes = $fixes; Tickets = $tickets }
}

function Get-SallahaAgo {
    param([datetime]$Time)
    $m = ((Get-Date) - $Time).TotalMinutes
    if ($m -lt 2) { return (T 'ago.now') }
    if ($m -lt 60) { return (T 'ago.min' @([math]::Floor($m))) }
    if ($m -lt 1440) { return (T 'ago.hours' @([math]::Floor($m / 60))) }
    $d = [math]::Floor($m / 1440); if ($d -eq 1) { return (T 'ago.day') }
    return (T 'ago.days' @($d))
}

function New-SallahaRunRow {
    param($Run)
    $title = (T ('pb.' + $Run.Playbook)); if ($title -eq ('pb.' + $Run.Playbook)) { $title = $Run.Playbook }
    $k = Get-SallahaResultKind $Run.State
    $col = switch ($k) { 'success' { $script:Colors.Success } 'warning' { $script:Colors.Warning } 'error' { $script:Colors.Error } default { $script:Colors.Info } }
    $glyph = switch ($k) { 'success' { $script:Glyphs.ok } 'warning' { $script:Glyphs.warn } 'error' { $script:Glyphs.error } default { $script:Glyphs.info } }
    $g = New-Object System.Windows.Controls.Grid; $g.Margin = (Thick 0 0 0 8)
    foreach ($w in @('Auto', '*', 'Auto')) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w); $g.ColumnDefinitions.Add($c) }
    $ic = New-SallahaIconText $glyph 14 $col
    $stl = (T ('state.' + $Run.State)); if ($stl -eq ('state.' + $Run.State)) { $stl = (T ('card.title.' + $Run.State)) }
    $tx = New-SallahaText ($title + $script:Dot + $stl) 14 '' -Wrap (Thick 12 0 12 0)
    $ago = New-SallahaText (Get-SallahaAgo $Run.Time) 12.5 $script:Colors.Muted
    [System.Windows.Controls.Grid]::SetColumn($tx, 1); [System.Windows.Controls.Grid]::SetColumn($ago, 2)
    [void]$g.Children.Add($ic); [void]$g.Children.Add($tx); [void]$g.Children.Add($ago)
    return $g
}

function Update-SallahaHome {
    Update-SallahaHero
    Update-SallahaNeeds
}

function Update-SallahaBanner {
    $a = @($script:Announcements | Where-Object { $_ }) | Select-Object -First 1
    if (-not $a) { $script:N.BannerBox.Visibility = 'Collapsed'; return }
    $col = switch ($a.Severity) { 'outage' { $script:Colors.Error } 'warning' { $script:Colors.Warning } default { $script:Colors.Info } }
    $until = ''; try { $until = ([datetime]$a.Until).ToLocalTime().ToString('ddd HH:mm') } catch { }
    $script:N.BannerBar.Background = (Brush $col); $script:N.BannerTitle.Foreground = (Brush $col)
    $script:N.BannerTitle.Text = [string]$a.Title; $script:N.BannerText.Text = ([string]$a.Message + '   ' + (T 'banner.footer' @($until)))
    $script:N.BannerBox.Visibility = 'Visible'
}

# ================================================================ ask box / matcher
function Invoke-SallahaText {
    Use-SallahaData
    $txt = ConvertTo-SallahaSafeText -Text $script:N.AskBox.Text -MaxLength 300 -SingleLine
    if (-not $txt) { return }
    $script:LastUserText = $txt; $script:LastTopicId = ''; $script:LastPrefill = @{}; $script:LastResult = $null
    $m = Find-SallahaIntent -Text $txt -Vocab $script:Vocab -Tickets $script:Tickets.Topics -HowTo $script:HowTo.Items
    # the user's text itself is never logged: only which intent / answer / topic matched and the scores
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'intent' -Data @{ status = $m.Status; kind = $m.Kind; intent = $m.Intent; prefill = @($m.Prefill.Keys); scores = @($m.Ranked | ForEach-Object { "$($_.Intent)=$($_.Score)" }) }
    if ($m.Kind -eq 'howto') {
        $a = $script:HowTo.Items[$m.HowToId]; $hid = [string]$m.HowToId
        Set-SallahaResultCard 'home' 'info' (L $a['title']) (T 'howto.found') '' @(@{ Text = (T 'howto.show'); Primary = $true; Action = [scriptblock]::Create("Show-SallahaSteps '$hid'") })
        Show-SallahaSteps $hid
        return
    }
    if ($m.Kind -eq 'ticket') {
        $script:LastTopicId = $m.TopicId; $script:LastPrefill = $m.Prefill
        $tt = L $script:Tickets.Topics[$m.TopicId]['title']
        $ann = Find-SallahaAnnouncement -Announcements $script:Announcements -Keys @($m.TopicId)
        if ($ann) { Set-SallahaResultCard 'home' 'warning' (T 'card.title.known') (T 'known.text' @($ann.Title)) }
        else { Set-SallahaResultCard 'home' 'info' (T 'card.title.ticketTopic' @($tt)) (T 'ticket.topic.text') }
        Open-SallahaTicket -TopicId $m.TopicId -Prefill $m.Prefill -Result $null
        return
    }
    if ($m.Status -eq 'match') {
        $pb = $script:Vocab.intents[$m.Intent].playbook
        $ann = Find-SallahaAnnouncement -Announcements $script:Announcements -Keys @($m.Intent, $pb)
        Invoke-SallahaPlaybookUI $pb 'home'
        if ($ann) { Show-SallahaBalloon (T 'known.text' @($ann.Title)) 'Info' 8000 }
        return
    }
    if ($m.Status -eq 'ambiguous') {
        $acts = @()
        foreach ($c in @($m.Choices | Where-Object { $_ } | Select-Object -First 3)) {
            $intent = [string]$c.Intent; if (-not $script:Vocab.intents.ContainsKey($intent)) { continue }
            $pb = [string]$script:Vocab.intents[$intent].playbook
            $label = (T ('tile.' + $intent)); if ($label -eq ('tile.' + $intent)) { $label = $intent }
            $acts += @{ Text = $label; Action = [scriptblock]::Create("Invoke-SallahaPlaybookUI '$pb' 'home'") }
        }
        Set-SallahaResultCard 'home' 'info' (T 'card.title.ambiguous') (T 'ambiguous') '' $acts
        return
    }
    $script:LastTopicId = 'other'
    Set-SallahaResultCard 'home' 'neutral' (T 'card.title.unknown') (T 'unknown') '' @(@{ Text = (T 'main.ticket'); Primary = $true; Action = { Open-SallahaTicket -TopicId 'other' -Result $null } })
}

function Start-SallahaLaunch {
    # v4.1: open Windows Update settings or start Office's own updater (fixed targets; the worker checks the allowlist again)
    param([string]$Target)
    if (-not (Test-SallahaLaunchTarget $Target)) { return }
    $origin = $script:Page; if (@('home', 'fix') -notcontains $origin) { $origin = 'home' }
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-launch' -Data @{ target = $Target }
    [void](Start-SallahaWorker @{ Kind = 'launch'; Target = $Target; Origin = $origin })
}

function Invoke-SallahaPlaybookUI {
    param([string]$PlaybookId, [string]$Origin = '')
    if (-not $Origin) { $Origin = $script:Page; if (@('home','fix') -notcontains $Origin) { $Origin = 'home' } }
    $script:LastResult = $null
    if ($Origin -ne $script:Page) { Show-SallahaPage $Origin }
    [void](Start-SallahaWorker @{ Kind = 'playbook'; PlaybookId = $PlaybookId; Interactive = $true; Origin = $Origin })
    Show-SallahaMain
}

function Invoke-SallahaTicketUI {
    # v1 ticket (tickets.json missing or invalid): report e-mail with the technical details, result shown inline
    param($Result)
    if (-not $Result) { $Result = @{ PlaybookId = 'manual'; RunId = (New-SallahaRunId); State = 'UserReported'; History = @(); Diagnosis = @{ Findings = @('User reported a problem Sallaha could not match') }; Error = $null } }
    [void](Start-SallahaWorker @{ Kind = 'ticket'; Result = $Result; UserText = $script:LastUserText; Origin = $script:Page })
}

# ================================================================ Fix page
function Update-SallahaFixPage {
    Use-SallahaData
    $n = $script:N
    Clear-SallahaGroup 'fix'; $n.FixList.Children.Clear()
    foreach ($grp in $script:FixGroups) {
        [void]$n.FixList.Children.Add((New-Object System.Windows.Controls.TextBlock -Property @{ Text = (T $grp.Key); FontSize = 16; FontWeight = [System.Windows.FontWeights]::SemiBold; Margin = (Thick 0 24 0 10) }))
        foreach ($row in $grp.Rows) {
            if ($row -like 'pb:*') {
                $pb = $row.Substring(3); $key = switch ($pb) { 'downloads.cleanup' { 'fix.downloads' } 'outlook.mailbox' { 'fix.mailbox' } default { 'pb.' + $pb } }
                $title = (T $key); $hint = (T ($key + '.sub'))
            } else {
                if (-not $script:Vocab.intents.ContainsKey($row)) { continue }
                $pb = [string]$script:Vocab.intents[$row].playbook; $title = (T ('tile.' + $row)); $hint = (T ('tile.' + $row + '.sub'))
            }
            $cc = $script:Chip[$row]; if (-not $cc) { $cc = @('#EBF1F9', '#002D62') }
            $b = New-SallahaRow $script:Glyphs[$row] $title $hint $null $cc[0] $cc[1]
            $b.Tag = @{ Playbook = $pb; Row = $row }
            Add-SallahaClick $b 'fix-row' { param($c) Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-tile' -Data @{ tile = [string]$c.Tag.Row }
                $script:LastUserText = ''; Invoke-SallahaPlaybookUI $c.Tag.Playbook 'fix' } -Group 'fix'
            [void]$n.FixList.Children.Add($b)
        }
    }
    # IT-approved no-code fixes (from the share), listed after the built-in ones
    if (@($script:NoCodeList).Count -gt 0) {
        [void]$n.FixList.Children.Add((New-Object System.Windows.Controls.TextBlock -Property @{ Text = (T 'fix.group.nocode'); FontSize = 16; FontWeight = [System.Windows.FontWeights]::SemiBold; Margin = (Thick 0 24 0 10) }))
        foreach ($nc in @($script:NoCodeList)) {
            $b = New-SallahaRow $script:Glyphs.nocode (L $nc.Title) (T 'fix.nocode.sub') $null '#FFF3D6' '#9A6700'
            $b.Tag = @{ Playbook = [string]$nc.Id; Row = 'nocode' }
            Add-SallahaClick $b 'fix-row' { param($c) Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-tile' -Data @{ tile = 'nocode'; id = [string]$c.Tag.Playbook }
                $script:LastUserText = ''; Invoke-SallahaPlaybookUI $c.Tag.Playbook 'fix' } -Group 'fix'
            [void]$n.FixList.Children.Add($b)
        }
    }
}

# ================================================================ Ask IT page (smart tickets, inline)
function Get-SallahaDefaultTopic { if ($script:Tickets.Topics.ContainsKey('other')) { return 'other' }; return @($script:Tickets.Topics.Keys | Sort-Object)[0] }

function Update-SallahaAskTopics {
    Use-SallahaData
    $n = $script:N
    Clear-SallahaGroup 'ask-topics'; $n.AskTopicList.Children.Clear()
    if (-not $script:Tickets.Valid -or $script:Tickets.Topics.Count -eq 0) { return }
    # most requested first (Service Desk's last 400 requests: passwords, printers, e-mail, Office), the rest A-Z, "other" last
    $top = @('password', 'printer-problem', 'email', 'office', 'slow-pc') | Where-Object { $script:Tickets.Topics.ContainsKey($_) }
    $rest = @($script:Tickets.Topics.Keys | Where-Object { $_ -ne 'other' -and $top -notcontains $_ } | Sort-Object { L $script:Tickets.Topics[$_]['title'] })
    $ids = @($top) + @($rest)
    if ($script:Tickets.Topics.ContainsKey('other')) { $ids += 'other' }
    $script:Ask.Ids = $ids
    foreach ($id in $ids) {
        $b = New-SallahaButton (L $script:Tickets.Topics[$id]['title']) 'NavBtn' (Thick 0 1 0 1)
        $b.Content.Margin = (Thick 12 8 12 8); $b.Content.TextWrapping = 'Wrap'; $b.Tag = $id
        Add-SallahaClick $b 'ask-topic' { param($c) Select-SallahaAskTopic ([string]$c.Tag) } -Group 'ask-topics'
        [void]$n.AskTopicList.Children.Add($b)
    }
}

function Update-SallahaMyRequests {
    # "My requests": the last few requests sent from this PC with their status (fixed status words, no free text)
    $n = $script:N
    if (-not $n.AskMyReqList) { return }
    $n.AskMyReqList.Children.Clear()
    $rows = @($script:MyRequests | Where-Object { $_ })
    if ($rows.Count -eq 0) { $n.AskMyReqBox.Visibility = 'Collapsed'; return }
    $n.AskMyReqBox.Visibility = 'Visible'
    foreach ($r in $rows) {
        $title = [string]$r.Topic
        if ($script:Tickets.Valid -and $script:Tickets.Topics.ContainsKey($title)) { $title = (L $script:Tickets.Topics[$title]['title']) }
        elseif ($title -like 'fix:*') { $title = (T ('pb.' + $title.Substring(4))) }
        $stText = (T ('req.status.' + [string]$r.Status))
        if ($r.SdpId) { $stText = ('{0} - #{1}' -f $stText, $r.SdpId) } elseif ($r.Ref) { $stText = ('{0} - SAL-R:{1}' -f $stText, $r.Ref) }
        $when = ''; try { $when = ([datetime]$r.When).ToString('dd MMM HH:mm', [Globalization.CultureInfo]::InvariantCulture) } catch { }
        $b = New-Object System.Windows.Controls.Border
        $b.Padding = (Thick 10 6 10 6); $b.Margin = (Thick 0 0 0 4); $b.CornerRadius = (New-Object System.Windows.CornerRadius 6)
        $b.Background = (Brush $script:Colors.Surface -Surface)
        $sp = New-Object System.Windows.Controls.StackPanel
        $t1 = New-Object System.Windows.Controls.TextBlock; $t1.Text = ('{0}  ({1})' -f $title, $when); $t1.TextWrapping = 'Wrap'
        $t2 = New-Object System.Windows.Controls.TextBlock; $t2.Text = $stText; $t2.FontWeight = 'SemiBold'; $t2.TextWrapping = 'Wrap'; $t2.Margin = (Thick 0 2 0 0)
        [void]$sp.Children.Add($t1); [void]$sp.Children.Add($t2); $b.Child = $sp
        [void]$n.AskMyReqList.Children.Add($b)
    }
}

function Update-SallahaAskTeams {
    # team picker: item 0 = default route (portal or helpdesk mailbox); the rest come from TicketTeams in the settings
    $n = $script:N
    $teams = @(); try { $teams = @(Get-SallahaTicketTeams -Config $script:CfgRes.Config) } catch { }
    if ($teams.Count -eq 0) { $script:Ask.TeamIds = @(''); $n.AskTeamRow.Visibility = 'Collapsed'; return }
    $keep = [int]$n.AskTeam.SelectedIndex
    $n.AskTeamLabel.Text = (T 'ticket.team.label')
    $n.AskTeam.Items.Clear(); [void]$n.AskTeam.Items.Add((T 'ticket.team.default'))
    $ids = @('')
    foreach ($t in $teams) { [void]$n.AskTeam.Items.Add((L $t.Name)); $ids += [string]$t.Id }
    $script:Ask.TeamIds = $ids
    if ($keep -lt 0 -or $keep -ge $ids.Count) { $keep = 0 }
    $n.AskTeam.SelectedIndex = $keep
    [System.Windows.Automation.AutomationProperties]::SetName($n.AskTeam, (T 'ticket.team.label'))
    $n.AskTeamRow.Visibility = 'Visible'
}

function Get-SallahaAskTeamId {
    $i = [int]$script:N.AskTeam.SelectedIndex
    $ids = @($script:Ask.TeamIds)
    if ($i -lt 1 -or $i -ge $ids.Count) { return '' }
    return [string]$ids[$i]
}

function Select-SallahaAskTopic {
    param([string]$TopicId, [hashtable]$Prefill = @{})
    Use-SallahaData
    if (-not $script:Tickets.Topics.ContainsKey($TopicId)) { $TopicId = Get-SallahaDefaultTopic }
    $n = $script:N; $script:Ask.TopicId = $TopicId; $script:Ask.Inputs = @{}
    if (-not $script:AskTeamsBound) { $script:AskTeamsBound = $true; $n.AskTeam.Add_SelectionChanged({ Invoke-SallahaSafe 'ask-team' { Update-SallahaAskPreview } -Private }) }
    Update-SallahaAskTeams
    foreach ($b in $n.AskTopicList.Children) { if ([string]$b.Tag -eq $TopicId) { $b.Background = (Brush $script:Colors.NavSel -Surface) } else { $b.ClearValue([System.Windows.Controls.Control]::BackgroundProperty) } }
    $topic = $script:Tickets.Topics[$TopicId]
    $n.AskTopicTitle.Text = (L $topic['title']); $n.AskError.Text = ''; $n.AskConfirm.Visibility = 'Collapsed'
    $n.AskFields.Children.Clear()
    foreach ($f in @($topic['fields'] | Where-Object { $_ })) {
        $g = New-Object System.Windows.Controls.Grid; $g.Margin = (Thick 0 0 0 10)
        foreach ($w in @('190', '*')) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w); $g.ColumnDefinitions.Add($c) }
        $lab = New-SallahaText (L $f['label']) 14 '' -Wrap; $lab.VerticalAlignment = 'Center'
        $pre = ''; if ($Prefill.ContainsKey($f['id'])) { $pre = [string]$Prefill[$f['id']] }
        if ([string]$f['type'] -eq 'choice') {
            $c = New-Object System.Windows.Controls.ComboBox; $c.MinHeight = 32
            [void]$c.Items.Add('')
            foreach ($ch in @($f['choices'])) { [void]$c.Items.Add([string]$ch['value']) }
            $c.SelectedItem = $pre; if ($c.SelectedIndex -lt 0) { $c.SelectedIndex = 0 }
            $c.Add_SelectionChanged({ Invoke-SallahaSafe 'ask-preview' { Update-SallahaAskPreview } -Private })
        } else {
            $c = New-Object System.Windows.Controls.TextBox; $c.MinHeight = 32; $c.Padding = (Thick 6 4 6 4); $c.VerticalContentAlignment = 'Center'
            $max = 15; if ($f.ContainsKey('max')) { $max = [int]$f['max'] }; $c.MaxLength = $max; $c.Text = $pre
            $c.FlowDirection = 'LeftToRight'   # codes, numbers and IP addresses
            $c.Add_TextChanged({ Invoke-SallahaSafe 'ask-preview' { Update-SallahaAskPreview } -Private })
        }
        [System.Windows.Automation.AutomationProperties]::SetName($c, (L $f['label']))
        [System.Windows.Controls.Grid]::SetColumn($c, 1)
        [void]$g.Children.Add($lab); [void]$g.Children.Add($c); [void]$n.AskFields.Children.Add($g)
        $script:Ask.Inputs[[string]$f['id']] = $c
    }
    $ann = Find-SallahaAnnouncement -Announcements $script:Announcements -Keys @($TopicId)
    $script:Ask.Announcement = $ann
    if ($ann) { $n.AskAnnText.Text = (T 'ticket.dialog.known' @($ann.Title)); $n.AskAnn.Visibility = 'Visible' } else { $n.AskAnn.Visibility = 'Collapsed' }
    Update-SallahaAskPreview
}

function Get-SallahaAskValues {
    $vals = @{}
    foreach ($k in $script:Ask.Inputs.Keys) { $c = $script:Ask.Inputs[$k]; if ($c -is [System.Windows.Controls.ComboBox]) { $vals[$k] = [string]$c.SelectedItem } else { $vals[$k] = [string]$c.Text } }
    return $vals
}

function Test-SallahaPortalMode {
    # true when the config has a valid https TicketPortalUrl: the ticket button opens the IT portal instead of an e-mail
    try { return [bool](Test-SallahaPortalUrl ([string]$script:CfgRes.Config.TicketPortalUrl)) } catch { return $false }
}

function Update-SallahaAskPreview {
    $n = $script:N; $n.AskError.Text = ''
    if (-not $script:Ask.TopicId) { $n.AskPreview.Text = ''; return }
    try {
        $tm = Get-SallahaAskTeamId
        $viaPortal = ((Test-SallahaPortalMode) -and -not $tm)
        $n.AskSendText.Text = (T $(if ($viaPortal) { 'ticket.dialog.send.portal' } else { 'ticket.dialog.send' }))
        $n.AskPrivacy.Text = (T $(if ($viaPortal) { 'ticket.dialog.privacy.portal' } else { 'ticket.dialog.privacy' }))
        if ($viaPortal) { $n.AskPreview.Text = (T 'ticket.dialog.previewPortal'); return }
        $m = New-SallahaTicketEmail -TopicId $script:Ask.TopicId -Topic $script:Tickets.Topics[$script:Ask.TopicId] -Values (Get-SallahaAskValues) -Config $script:CfgRes.Config -TeamId $tm
        # LRM marks keep the brackets of the subject left-to-right inside Arabic text (WPF ignores LRE/PDF embeddings)
        $n.AskPreview.Text = (T 'ticket.dialog.preview' @(($script:Lrm + $m.To + $(if ($m.Cc) { '  |  Cc: ' + $m.Cc } else { '' }) + $script:Lrm), ($script:Lrm + $m.Subject + $script:Lrm)))
    } catch { $n.AskPreview.Text = '' }
}

function Open-SallahaTicket {
    # the smart-ticket form is a page; the ask box can prefill topic, fields and description.
    param([string]$TopicId = '', [hashtable]$Prefill = @{}, $Description = $null, $Result = $script:LastResult)
    Use-SallahaData
    if (-not $script:Tickets.Valid -or $script:Tickets.Topics.Count -eq 0) { Invoke-SallahaTicketUI $Result; return }
    if (-not $TopicId -or -not $script:Tickets.Topics.ContainsKey($TopicId)) { $TopicId = Get-SallahaTopicForResult $Result }
    if ($null -eq $Description) { $Description = $script:LastUserText }
    $script:Ask.Result = $Result; $script:Ask.KnownOk = $false
    Hide-SallahaResultCard 'ask'
    Show-SallahaPage 'ask'
    Select-SallahaAskTopic $TopicId $Prefill
    $d = $script:N.AskDesc; $d.Text = [string]$Description
    $d.FlowDirection = $(if ([string]$Description -match '[\u0600-\u06FF]') { 'RightToLeft' } else { 'LeftToRight' })
    Show-SallahaMain
}

function Submit-SallahaAsk {
    param([switch]$Confirmed)
    $n = $script:N; $topic = $script:Tickets.Topics[$script:Ask.TopicId]
    $vals = Get-SallahaAskValues
    foreach ($f in @($topic['fields'] | Where-Object { $_ })) {
        $chk = Test-SallahaFieldValue -Field $f -Value $vals[[string]$f['id']]
        if (-not $chk.Ok) { $n.AskError.Text = (T 'ticket.dialog.fieldError' @((L $f['label']).TrimEnd('?'))); [void]$script:Ask.Inputs[[string]$f['id']].Focus(); return }
        $vals[[string]$f['id']] = $chk.Value
    }
    $descText = ConvertTo-SallahaSafeText -Text $n.AskDesc.Text -MaxLength 1000
    if ($script:Ask.TopicId -eq 'other' -and $descText.Length -lt 5) { $n.AskError.Text = (T 'ticket.dialog.needDescription'); [void]$n.AskDesc.Focus(); return }
    if ($script:Ask.Announcement -and -not $script:Ask.KnownOk) {
        $script:Ask.ConfirmKind = 'known'
        $n.AskConfirmText.Text = (T 'ask.known' @([string]$script:Ask.Announcement.Title)); $n.AskConfirmYesText.Text = (T 'ask.known.send'); $n.AskConfirmNoText.Text = (T 'ask.known.wait')
        $n.AskConfirm.Visibility = 'Visible'; [void]$n.AskConfirmNo.Focus(); return
    }
    $state = Read-SallahaState -Path $script:Paths.State
    $al = Test-SallahaTicketAllowed -State $state -TopicId $script:Ask.TopicId -MaxPerDay ([int]$script:CfgRes.Config.TicketMaxPerDay)
    if (-not $al.Ok -and $al.Reason -eq 'daily-cap') { $n.AskError.Text = (T 'ticket.cap'); return }
    if (-not $al.Ok -and $al.Reason -eq 'recent-same-topic' -and -not $Confirmed) {
        $script:Ask.ConfirmKind = 'recent'; $n.AskConfirmYesText.Text = (T 'ask.recent.send'); $n.AskConfirmNoText.Text = (T 'ticket.dialog.cancel')
        $n.AskConfirmText.Text = (T 'ticket.recent'); $n.AskConfirm.Visibility = 'Visible'; [void]$n.AskConfirmNo.Focus(); return
    }
    $n.AskConfirm.Visibility = 'Collapsed'
    $annId = ''; if ($script:Ask.Announcement) { $annId = [string]$script:Ask.Announcement.Id }
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-ticket' -Data @{ topic = $script:Ask.TopicId; fields = @($vals.Keys | Where-Object { $vals[$_] }); announcement = $annId }   # names only
    [void](Start-SallahaWorker @{ Kind = 'ticket2'; TeamId = (Get-SallahaAskTeamId); TopicId = $script:Ask.TopicId; Values = $vals; Description = $descText; AnnouncementId = $annId; Result = $script:Ask.Result; Origin = 'ask' })
}

# ================================================================ Help page
function Update-SallahaHelpList {
    Use-SallahaData
    $n = $script:N; $script:HelpCurrent = ''
    $n.HelpDetail.Visibility = 'Collapsed'; $n.HelpListView.Visibility = 'Visible'
    Clear-SallahaGroup 'help'; $n.HelpList.Children.Clear()
    $q = ([string]$n.HelpSearch.Text).Trim().ToLowerInvariant()
    $ids = @($script:HowTo.Items.Keys | Sort-Object { L $script:HowTo.Items[$_]['title'] })
    $shown = 0
    foreach ($id in $ids) {
        $a = $script:HowTo.Items[$id]; $title = L $a['title']
        if ($q) {
            $hay = (@($title, [string]$a['title']['en'], [string]$a['title']['ar']) + @($a['subjects']) + @($a['phrases'])) -join ' '
            if ($hay.ToLowerInvariant().IndexOf($q) -lt 0) { continue }
        }
        $b = New-SallahaRow $script:Glyphs.info $title ''
        $b.Tag = $id
        Add-SallahaClick $b 'help-row' { param($c) Show-SallahaSteps ([string]$c.Tag) } -Group 'help'
        [void]$n.HelpList.Children.Add($b); $shown++
    }
    $n.HelpNone.Visibility = $(if ($shown -eq 0) { 'Visible' } else { 'Collapsed' })
}

function Show-SallahaSteps {
    # self-help answer shown in the Help page: numbered steps, optional action, and a way to still reach IT
    param([string]$HowToId)
    Use-SallahaData
    if (-not $script:HowTo.Items.ContainsKey($HowToId)) { return }
    $a = $script:HowTo.Items[$HowToId]; $n = $script:N
    if ($script:Page -ne 'help') { Show-SallahaPage 'help' }
    $script:HelpCurrent = $HowToId
    $n.HelpListView.Visibility = 'Collapsed'; $n.HelpDetail.Visibility = 'Visible'
    $n.HelpTitle.Text = (L $a['title'])
    $lk = 'en'; if ($script:IsRtl -and $a['steps']['ar']) { $lk = 'ar' }
    $n.HelpSteps.Children.Clear(); $i = 0
    foreach ($s in @($a['steps'][$lk])) {
        $i++
        $g = New-Object System.Windows.Controls.Grid; $g.Margin = (Thick 0 0 0 12)
        foreach ($w in @('Auto', '*')) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w); $g.ColumnDefinitions.Add($c) }
        $num = New-Object System.Windows.Controls.Border; $num.Width = 26; $num.Height = 26; $num.CornerRadius = 13; $num.Background = (Brush $script:Colors.Navy -Surface); $num.VerticalAlignment = 'Top'
        $nt = New-SallahaText ([string]$i) 13 '#FFFFFF' -Semi; $nt.HorizontalAlignment = 'Center'; $nt.VerticalAlignment = 'Center'; $num.Child = $nt
        $tx = New-SallahaText ([string]$s) 15 '' -Wrap (Thick 12 2 0 0)
        [System.Windows.Controls.Grid]::SetColumn($tx, 1); [void]$g.Children.Add($num); [void]$g.Children.Add($tx)
        [void]$n.HelpSteps.Children.Add($g)
    }
    Clear-SallahaGroup 'help-actions'; $n.HelpActions.Children.Clear()
    $got = New-SallahaButton (T 'howto.dialog.close') 'PrimaryBtn' (Thick 0 0 8 8)
    Add-SallahaClick $got 'help-gotit' { param($c) Update-SallahaHelpList } -Group 'help-actions'
    [void]$n.HelpActions.Children.Add($got)
    $act = [string]$a['action']
    if ($act) {
        $txt = (T 'howto.dialog.doTicket'); if ($act -like 'playbook:*') { $txt = (T 'howto.dialog.doFix') }
        $ab = New-SallahaButton $txt 'SecondaryBtn' (Thick 0 0 8 8); $ab.Tag = $act
        Add-SallahaClick $ab 'help-action' { param($c) $x = [string]$c.Tag
            if ($x -match '^ticket:(.+)$') { Open-SallahaTicket -TopicId $Matches[1] -Result $null } elseif ($x -match '^playbook:(.+)$') { Invoke-SallahaPlaybookUI $Matches[1] 'home' } } -Group 'help-actions'
        [void]$n.HelpActions.Children.Add($ab)
    }
    $tid = 'other'; if ($act -match '^ticket:(.+)$') { $tid = $Matches[1] }
    $still = New-SallahaButton (T 'howto.dialog.ticket') 'LinkBtn' (Thick 8 0 8 8); $still.Tag = $tid
    Add-SallahaClick $still 'help-still' { param($c) Open-SallahaTicket -TopicId ([string]$c.Tag) -Result $null } -Group 'help-actions'
    [void]$n.HelpActions.Children.Add($still)
    $n.PageScroll.ScrollToTop()
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'howto' -Data @{ id = $HowToId }
}

# ================================================================ Activity page
function Update-SallahaActivity {
    $n = $script:N
    $act = $null; try { $act = Get-SallahaActivity } catch { }
    if (-not $act) { $act = @{ Runs = @(); Fixes = 0; Tickets = 0 } }
    $n.ActFixesNum.Text = [string]$act.Fixes; $n.ActSavedNum.Text = (T 'activity.saved.value' @(($act.Fixes * 15))); $n.ActTicketsNum.Text = [string]$act.Tickets
    $n.ActList.Children.Clear()
    $runs = @($act.Runs | Where-Object { $_.State -eq 'Fixed' } | Select-Object -First 20)   # what was fixed for the user; declines and dry runs stay in the log
    if ($runs.Count -eq 0) { [void]$n.ActList.Children.Add((New-SallahaText (T 'activity.none') 14 $script:Colors.Muted)); return }
    $card = New-Object System.Windows.Controls.Border; $card.Style = $script:Win.FindResource('CardBox'); $card.Padding = (Thick 20 16 20 8)
    $sp = New-Object System.Windows.Controls.StackPanel
    foreach ($r in $runs) { [void]$sp.Children.Add((New-SallahaRunRow $r)) }
    $card.Child = $sp; [void]$n.ActList.Children.Add($card)
}

# ================================================================ window placement (ui-state.json, DIPs)
function Get-SallahaUiStatePath { return (Join-Path $script:Paths.Data 'ui-state.json') }

function Restore-SallahaPlacement {
    $w = $script:Win
    $wa = [System.Windows.SystemParameters]::WorkArea
    $ok = $false
    try {
        $p = Get-SallahaUiStatePath
        if (Test-Path -LiteralPath $p) {
            $s = Read-SallahaJson -Path $p
            $l = [double]$s.Left; $t = [double]$s.Top; $wd = [double]$s.Width; $h = [double]$s.Height
            $vx = [System.Windows.SystemParameters]::VirtualScreenLeft; $vy = [System.Windows.SystemParameters]::VirtualScreenTop
            $vw = [System.Windows.SystemParameters]::VirtualScreenWidth; $vh = [System.Windows.SystemParameters]::VirtualScreenHeight
            $nums = @($l, $t, $wd, $h) | Where-Object { [double]::IsNaN($_) -or [double]::IsInfinity($_) }
            if (@($nums).Count -eq 0 -and $wd -ge $w.MinWidth -and $h -ge $w.MinHeight -and $wd -le $vw -and $h -le $vh -and
                $l -ge $vx -and $t -ge $vy -and ($l + $wd) -le ($vx + $vw) -and ($t + $h) -le ($vy + $vh)) {
                $w.WindowStartupLocation = 'Manual'; $w.Left = $l; $w.Top = $t; $w.Width = $wd; $w.Height = $h; $ok = $true
                if ($s.Maximized) { $script:StartMaximized = $true }
            }
        }
    } catch { }
    if (-not $ok) {
        $w.WindowStartupLocation = 'Manual'
        $w.Width = [math]::Min(1120, $wa.Width); $w.Height = [math]::Min(720, $wa.Height)
        $w.Left = $wa.Left + [math]::Max(0, ($wa.Width - $w.Width) / 2); $w.Top = $wa.Top + [math]::Max(0, ($wa.Height - $w.Height) / 2)
    }
}

function Save-SallahaPlacement {
    try {
        $w = $script:Win; $b = $w.RestoreBounds
        if ($b.IsEmpty -or [double]::IsInfinity($b.Width)) { $b = New-Object System.Windows.Rect($w.Left, $w.Top, $w.ActualWidth, $w.ActualHeight) }
        $s = @{ Left = [math]::Round($b.Left); Top = [math]::Round($b.Top); Width = [math]::Round($b.Width); Height = [math]::Round($b.Height); Maximized = ($w.WindowState -eq 'Maximized') }
        Write-SallahaTextFile -Path (Get-SallahaUiStatePath) -Text ($s | ConvertTo-Json)
    } catch { }
}

function Test-SallahaOnScreen {
    $w = $script:Win
    $vx = [System.Windows.SystemParameters]::VirtualScreenLeft; $vy = [System.Windows.SystemParameters]::VirtualScreenTop
    $vw = [System.Windows.SystemParameters]::VirtualScreenWidth; $vh = [System.Windows.SystemParameters]::VirtualScreenHeight
    return ($w.Left -ge $vx - 8 -and $w.Top -ge $vy - 8 -and ($w.Left + $w.Width) -le ($vx + $vw + 8) -and ($w.Top + $w.Height) -le ($vy + $vh + 8))
}

function Show-SallahaMain {
    $w = $script:Win
    if (-not (Test-SallahaOnScreen)) {   # dock/undock or resolution change pushed it away: back to the primary work area
        $wa = [System.Windows.SystemParameters]::WorkArea
        $w.Width = [math]::Min($w.Width, $wa.Width); $w.Height = [math]::Min($w.Height, $wa.Height)
        $w.Left = $wa.Left + ($wa.Width - $w.Width) / 2; $w.Top = $wa.Top + ($wa.Height - $w.Height) / 2
    }
    if (-not $w.IsVisible) { $w.Show() }
    if (-not $script:Shown) {
        $script:Shown = $true
        $ms = 0; try { $ms = [int]((Get-Date) - [System.Diagnostics.Process]::GetCurrentProcess().StartTime).TotalMilliseconds } catch { }
        Set-SallahaMark 'show'
        Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-shown' -Data @{ engine = 'wpf'; msSinceProcessStart = $ms; rtl = $script:IsRtl; msUiStart = $script:TUi; msWindowBuilt = $script:TBuilt; msBeforeShow = [int]((Get-Date) - $script:T0).TotalMilliseconds; marks = $script:Marks }
        if ($script:StartMaximized) { $w.WindowState = 'Maximized' }
    }
    if ($w.WindowState -eq 'Minimized') { $w.WindowState = 'Normal' }
    $w.Topmost = $true; [void]$w.Activate(); $w.Topmost = $false
    Update-SallahaHero
    # first open and nothing checked yet: check now instead of showing "not checked" for two minutes
    if ($null -eq $script:CheckedAt -and -not $script:Worker -and (Get-Date) -ge $script:PausedUntil) {
        [void]$w.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::ApplicationIdle, [Action]{ Invoke-SallahaSafe 'first-check' {
            if ($null -eq $script:CheckedAt -and -not $script:Worker) { [void](Start-SallahaWorker @{ Kind = 'checks'; Housekeeping = $script:FirstCheck; Origin = 'home' }); $script:FirstCheck = $false } } })
    }
}

function Exit-Sallaha {
    $script:Exiting = $true
    if ($script:Overlay.Open) { Submit-SallahaConsent 'no' 'exit' }
    Save-SallahaPlacement
    try { $script:Tray.Visible = $false } catch { }
    try { $script:Win.Close() } catch { }
    $script:Win.Dispatcher.InvokeShutdown()
}

# ================================================================ test seam for the live drivers (dry run)
function Get-SallahaUiState {
    $n = $script:N
    $tk = $null
    if ($script:Page -eq 'ask' -and $script:Ask.TopicId) { $tk = @{ Topic = $script:Ask.TopicId; Values = (Get-SallahaAskValues); DescRtl = [string]$n.AskDesc.FlowDirection; Preview = $n.AskPreview.Text; TeamVisible = ([string]$n.AskTeamRow.Visibility -eq 'Visible'); TeamCount = [int]$n.AskTeam.Items.Count; TeamIndex = [int]$n.AskTeam.SelectedIndex; TeamId = (Get-SallahaAskTeamId); Send = [string]$n.AskSendText.Text } }
    $res = @{}; foreach ($k in $script:R.Keys) { $res[$k] = @{ Visible = ([string]$script:R[$k].Root.Visibility -eq 'Visible'); Kind = $script:R[$k].Kind; Title = $script:R[$k].Title.Text; Text = [string]$script:R[$k].Text.Text; Detail = [string]$script:R[$k].Detail.Text } }
    $focus = ''; try { $fe = [System.Windows.Input.Keyboard]::FocusedElement; if ($fe -and $fe.Name) { $focus = [string]$fe.Name } } catch { }
    $lr = ''; if ($script:LastResult) { $lr = "$($script:LastResult.PlaybookId):$($script:LastResult.State)" }
    return @{
        Page = $script:Page; Busy = ([bool]($script:Worker -and $script:Worker.Job.Kind -ne 'checks') -or [bool]$script:PendingJob); Checking = [bool]($script:Worker -and $script:Worker.Job.Kind -eq 'checks')
        Overlay = $script:Overlay.Open; OverlayTitle = $n.ConsentTitle.Text; OverlayFiles = @(([string]$n.ConsentList.Text) -split "`r`n" | Where-Object { $_ }).Count
        OverlayDefault = [bool]$n.ConsentNo.IsDefault; YesIsDefault = [bool]$n.ConsentYes.IsDefault; ContentEnabled = [bool]$n.ContentRoot.IsEnabled; Focus = $focus
        Ticket = $tk; Results = $res; Last = $lr; HeroTitle = $n.HeroTitle.Text; HeroFacts = $n.HeroText.Text; HeroAction = $(if ($script:HeroAction) { [string]$script:HeroAction.Kind } else { '' }); CheckedAt = $script:CheckedAt
        Needs = @(Get-SallahaNeeds | ForEach-Object { $_.Id }); Flow = [string]$script:Win.FlowDirection; Visible = [bool]$script:Win.IsVisible
        HelpOpen = $script:HelpCurrent; Window = $script:Win; Clipped = (Get-SallahaClipped); Size = ('{0:N0}x{1:N0}' -f $script:Win.ActualWidth, $script:Win.ActualHeight)
        Welcome = [bool]$script:Welcome.Open; WelcomeStep = $(if ($script:Welcome.Open) { [int]$script:Welcome.Step } else { 0 }); WelcomeTitle = $n.WelcomeTitle.Text
        Theme = $script:Theme; Version = $script:Version; Credit = ($n.HomeSignName.Text + ' | ' + $n.HomeSignRole.Text)
        Health = $(if ($script:Health) { [int]$script:Health.Score } else { -1 }); IsIt = $script:IsIt; Caption = $n.PageCaption.Text
        ConsentLater = ([string]$n.ConsentLater.Visibility -eq 'Visible'); Slots = [int]$n.ConsentSlots.Children.Count
        ResultActions = @(@($script:R.Keys) | ForEach-Object { $k = $_; @($script:R[$k].Actions.Children | ForEach-Object { $k + ':' + [string]$_.Content.Text }) })
        AboutDiag = [string]$n.AboutDiag.Text; AboutNote = [string]$n.AboutNote.Text; ItStatus = [string]$n.ItStatus.Text; QueueCount = [int]$n.ActQueue.Children.Count
        AskConfirm = $(if ([string]$n.AskConfirm.Visibility -eq 'Visible') { [string]$n.AskConfirmText.Text } else { '' })
    }
}

function Get-SallahaClipped {
    # names of visible key controls that stick out of the window sideways (layout check at small sizes / large text)
    $root = $script:N.RootGrid; $out = @()
    foreach ($nm in @('HeroCheck','HeroPrimary','AskGo','HeroTitle','PageTitle','NavActivityText','NavTrust','AskSend','ConsentYes','ConsentNo','AskTopicTitle','HelpTitle')) {
        $el = $script:N[$nm]; if (-not $el -or -not $el.IsVisible -or $el.ActualWidth -le 0) { continue }
        try {
            $r = $el.TransformToAncestor($root).TransformBounds((New-Object System.Windows.Rect(0, 0, $el.ActualWidth, $el.ActualHeight)))
            if ($r.Left -lt -1 -or $r.Right -gt ($root.ActualWidth + 1)) { $out += $nm }
        } catch { }
    }
    # the rail: the last visible nav item must end above About (no item hidden under the bottom block)
    try {
        $nav = $script:N.NavScroll; $about = $script:N.NavAbout
        $nb = $nav.TransformToAncestor($root).TransformBounds((New-Object System.Windows.Rect(0, 0, $nav.ActualWidth, $nav.ActualHeight)))
        $ab = $about.TransformToAncestor($root).TransformBounds((New-Object System.Windows.Rect(0, 0, $about.ActualWidth, $about.ActualHeight)))
        if ($nb.Bottom -gt ($ab.Top + 1)) { $out += 'NavRail' }   # on very small screens the rail scrolls (mouse wheel) instead of hiding items
    } catch { }
    return ,$out
}

function Invoke-SallahaUiAction {
    # the drivers' only way in: runs on the UI thread (queued), same paths a user's click takes
    param([Parameter(Mandatory)][string]$Name, [string]$Arg = '')
    $sb = switch ($Name) {
        'ask'        { { param($a) Show-SallahaPage 'home'; $script:N.AskBox.Text = $a; Invoke-SallahaText } }
        'team'       { { param($a) $script:N.AskTeam.SelectedIndex = [int]$a } }
        'page'       { { param($a) Show-SallahaPage $a } }
        'playbook'   { { param($a) Invoke-SallahaPlaybookUI $a } }
        'howto'      { { param($a) Show-SallahaSteps $a } }
        'gotit'      { { param($a) Update-SallahaHelpList } }
        'check'      { { param($a) [void](Start-SallahaWorker @{ Kind = 'checks'; Housekeeping = $false; Origin = 'home' }) } }
        'consent-no' { { param($a) Submit-SallahaConsent 'no' 'driver' } }
        'consent-yes' { { param($a) Submit-SallahaConsent 'yes' 'driver' } }   # real-fix check only (tools\LiveUIv4Real.cmd)
        'size'       { { param($a) $w = $script:Win; $w.WindowState = 'Normal'
                         if ($a -eq 'min') { $w.Width = $w.MinWidth; $w.Height = $w.MinHeight } else { $w.Width = 1120; $w.Height = 720 } } }
        'exit'       { { param($a) Exit-Sallaha } }
        'welcome-next' { { param($a) Submit-SallahaWelcome 'next' } }
        'privacy'    { { param($a) Open-SallahaWelcome -Step 2 -ReadOnly } }
        'consent-later' { { param($a) Show-SallahaScheduleSlots } }
        'result'     { { param($a) $p = $a.Split('|'); $r0 = $script:R[$p[0]]; foreach ($b in @($r0.Actions.Children)) { if ([string]$b.Content.Text -eq $p[1]) { & $b.Tag.Action; break } } } }
        'diagnostics' { { param($a) Show-SallahaPage 'about'; Start-SallahaDiagnostics } }
        'verify-log' { { param($a) Show-SallahaPage 'about'; Test-SallahaAuditUi } }
        'followup'   { { param($a) Show-SallahaFollowUp @{ PlaybookId = $a; RunId = 'driver' } } }
        'it-report'  { { param($a) $p = $a.Split('|'); $script:N.ItStatus.Text = (T 'it.building'); [void](Start-SallahaWorker @{ Kind = 'report'; Period = $p[0]; OutDir = $p[1]; NoOpen = $true; Origin = 'it'; Quiet = $true }) } }
        default      { throw "unknown ui action $Name" }
    }
    if (-not $script:UiQueue) { $script:UiQueue = New-Object System.Collections.Queue }
    $script:UiQueue.Enqueue(@{ Name = $Name; Sb = $sb; Arg = $Arg })
    [void]$script:Win.Dispatcher.BeginInvoke([Action]{ $q = $script:UiQueue.Dequeue(); Invoke-SallahaSafe ('driver-' + $q.Name) { & $q.Sb $q.Arg } })
}

function Save-SallahaWindowImage {
    # renders the window content to a JPEG (driver screenshots; works even when another window covers it)
    param([Parameter(Mandatory)][string]$Path)
    $w = $script:Win; $root = $script:N.RootGrid
    $dpi = 96.0; try { $m = [System.Windows.PresentationSource]::FromVisual($w).CompositionTarget.TransformToDevice; $dpi = 96.0 * $m.M11 } catch { }
    $wd = [int][math]::Ceiling($root.ActualWidth * $dpi / 96.0); $ht = [int][math]::Ceiling($root.ActualHeight * $dpi / 96.0)
    $bmp = New-Object System.Windows.Media.Imaging.RenderTargetBitmap($wd, $ht, $dpi, $dpi, [System.Windows.Media.PixelFormats]::Pbgra32)
    $bmp.Render($w)   # the window, not the grid: it carries the RTL mirror and the page background
    $enc = New-Object System.Windows.Media.Imaging.JpegBitmapEncoder; $enc.QualityLevel = 90
    $enc.Frames.Add([System.Windows.Media.Imaging.BitmapFrame]::Create($bmp))
    $fs = [System.IO.File]::Create($Path); try { $enc.Save($fs) } finally { $fs.Dispose() }
}

# ================================================================ tray icon
function Get-SallahaInitials {
    # "By Mohamed Kotb" -> "MK" (the credit is never translated)
    param([string]$Name)
    $w = @(($Name -replace '^\s*By\s+', '') -split '\s+' | Where-Object { $_ })
    if ($w.Count -eq 0) { return '' }
    return (($w | Select-Object -First 2 | ForEach-Object { $_.Substring(0, 1).ToUpperInvariant() }) -join '')
}

function New-SallahaIcon {
    # the Sallaha mark: cream tile, graphite hexagon (nut), amber pulse. Same drawing as New-SallahaBitmap in Sallaha.Shell.psm1.
    $bmp = New-Object System.Drawing.Bitmap 32, 32
    $g = [System.Drawing.Graphics]::FromImage($bmp); $g.SmoothingMode = 'AntiAlias'
    $p = New-Object System.Drawing.Drawing2D.GraphicsPath; $r = 8; $d = 2 * $r
    $p.AddArc(0, 0, $d, $d, 180, 90); $p.AddArc(31 - $d, 0, $d, $d, 270, 90); $p.AddArc(31 - $d, 31 - $d, $d, $d, 0, 90); $p.AddArc(0, 31 - $d, $d, $d, 90, 90); $p.CloseFigure()
    $br = New-Object System.Drawing.SolidBrush ([System.Drawing.Color]::FromArgb(248, 244, 236)); $g.FillPath($br, $p)
    $hex = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(16, 3.5)), (New-Object System.Drawing.PointF(26.8, 9.75)), (New-Object System.Drawing.PointF(26.8, 22.25)), (New-Object System.Drawing.PointF(16, 28.5)), (New-Object System.Drawing.PointF(5.2, 22.25)), (New-Object System.Drawing.PointF(5.2, 9.75)))
    $pen = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(37, 35, 32)), 3.0; $pen.LineJoin = 'Round'; $g.DrawPolygon($pen, $hex)
    $pl = [System.Drawing.PointF[]]@((New-Object System.Drawing.PointF(9.5, 16)), (New-Object System.Drawing.PointF(13.5, 16)), (New-Object System.Drawing.PointF(15.3, 11)), (New-Object System.Drawing.PointF(18, 21)), (New-Object System.Drawing.PointF(19.8, 16)), (New-Object System.Drawing.PointF(22.5, 16)))
    $pen2 = New-Object System.Drawing.Pen ([System.Drawing.Color]::FromArgb(229, 154, 12)), 2.4; $pen2.LineJoin = 'Round'; $pen2.StartCap = 'Round'; $pen2.EndCap = 'Round'; $g.DrawLines($pen2, $pl)
    $g.Dispose(); $br.Dispose(); $pen.Dispose(); $pen2.Dispose(); $p.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}

# ================================================================ v4: theme, first run, about, feedback, undo, schedule, IT console
function Convert-SallahaThemeXaml { param([string]$X) $b = Convert-SallahaBrandText $X; if ($script:Theme -eq 'dark') { return (ConvertTo-SallahaDarkXaml $b) }; return $b }

function Read-SallahaPrefs {
    $p = @{ PrivacyAccepted = ''; AcceptedAt = '' }
    try { if (Test-Path -LiteralPath $script:Paths.Prefs) { $r = Read-SallahaJson -Path $script:Paths.Prefs; foreach ($k in @($r.Keys)) { $p[$k] = $r[$k] } } } catch { }
    return $p
}

function Test-SallahaPrivacyOk { return ([string]$script:Prefs.PrivacyAccepted -eq $script:PrivacyVersion) }

function New-SallahaBullet {
    param([string]$Text, [int]$Glyph = 0xE73E, [string]$Color = '#188048')
    $row = New-Object System.Windows.Controls.Grid; $row.Margin = (Thick 0 4 0 4)
    foreach ($w in @('Auto', '*')) { $c = New-Object System.Windows.Controls.ColumnDefinition; $c.Width = (New-Object System.Windows.GridLengthConverter).ConvertFromString($w); $row.ColumnDefinitions.Add($c) }
    $i = New-SallahaIconText $Glyph 13 $Color; $i.VerticalAlignment = 'Top'; $i.Margin = (Thick 0 3 10 0)
    $t = New-SallahaText $Text 14 '' -Wrap; [System.Windows.Controls.Grid]::SetColumn($t, 1)
    [void]$row.Children.Add($i); [void]$row.Children.Add($t)
    return $row
}

function Get-SallahaPrivacyLines {
    $lines = @(@{ T = (T 'privacy.p1'); G = 0xE946; C = $script:Colors.Info }, @{ T = (T 'privacy.p2'); G = 0xE946; C = $script:Colors.Info })
    if ([string]$script:CfgRes.Config.StatsSharePath) { $lines += @{ T = (T 'privacy.p3.on'); G = 0xE946; C = $script:Colors.Info } } else { $lines += @{ T = (T 'privacy.p3.off'); G = 0xE946; C = $script:Colors.Info } }
    $lines += @{ T = (T 'privacy.p4'); G = 0xE711; C = $script:Colors.Error }
    $lines += @{ T = (T 'privacy.p5'); G = 0xE73E; C = $script:Colors.Success }
    return $lines
}

function Open-SallahaWelcome {
    param([int]$Step = 1, [switch]$ReadOnly)
    $script:Welcome = @{ Open = $true; Step = $Step; ReadOnly = [bool]$ReadOnly }
    Set-SallahaWelcomeStep
    $script:N.ContentRoot.IsEnabled = $false
    $script:N.WelcomeOverlay.Visibility = 'Visible'; Start-SallahaFadeIn $script:N.WelcomeCard 240 10
    [void]$script:Win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Input, [Action]{ [void]$script:N.WelcomeNext.Focus() })
}

function Set-SallahaWelcomeStep {
    $n = $script:N; $w = $script:Welcome
    $n.WelcomeList.Children.Clear()
    $n.WelcomeCredit.Text = (T 'credit.line')
    if ($w.Step -eq 1) {
        $n.WelcomeLogo.Visibility = 'Visible'; $n.WelcomeGlyph.Visibility = 'Collapsed'; $n.WelcomeTile.Background = (Brush '#F8F4EC'); $n.WelcomeStep.Text = (T 'welcome.step' @(1, 2))
        $n.WelcomeTitle.Text = (T 'welcome.title'); $n.WelcomeText.Text = (T 'welcome.text')
        foreach ($k in @('welcome.b1', 'welcome.b2', 'welcome.b3')) { [void]$n.WelcomeList.Children.Add((New-SallahaBullet (T $k) 0xE73E $script:Colors.Success)) }
        $n.WelcomeFoot.Text = ''; $n.WelcomeNextText.Text = (T 'welcome.next'); $n.WelcomeAlt.Visibility = 'Collapsed'
    } else {
        $n.WelcomeLogo.Visibility = 'Collapsed'; $n.WelcomeGlyph.Visibility = 'Visible'; $n.WelcomeTile.Background = (Brush '#FDB913'); $n.WelcomeGlyph.Text = (G 0xE72E); $n.WelcomeStep.Text = $(if ($w.ReadOnly) { T 'privacy.caption' } else { T 'welcome.step' @(2, 2) })
        $n.WelcomeTitle.Text = (T 'privacy.title'); $n.WelcomeText.Text = (T 'privacy.text')
        foreach ($l in (Get-SallahaPrivacyLines)) { [void]$n.WelcomeList.Children.Add((New-SallahaBullet $l.T $l.G $l.C)) }
        $n.WelcomeFoot.Text = (T 'privacy.foot')
        $n.WelcomeNextText.Text = $(if ($w.ReadOnly) { T 'privacy.close' } else { T 'privacy.accept' })
        $n.WelcomeAltText.Text = (T 'privacy.exit'); $n.WelcomeAlt.Visibility = $(if ($w.ReadOnly) { 'Collapsed' } else { 'Visible' })
    }
    [System.Windows.Automation.AutomationProperties]::SetName($n.WelcomeNext, $n.WelcomeNextText.Text)
}

function Submit-SallahaWelcome {
    param([string]$Which)
    $w = $script:Welcome; if (-not $w -or -not $w.Open) { return }
    if ($Which -eq 'alt') { Write-SallahaLog -LogDir $script:Paths.Logs -Event 'privacy' -Data @{ answer = 'exit' }; Exit-Sallaha; return }
    if ($w.Step -eq 1) { $w.Step = 2; Set-SallahaWelcomeStep; return }
    if (-not $w.ReadOnly) {
        $script:Prefs.PrivacyAccepted = $script:PrivacyVersion; $script:Prefs.AcceptedAt = (Get-Date).ToString('o')
        try { Write-SallahaTextFile -Path $script:Paths.Prefs -Text ($script:Prefs | ConvertTo-Json) } catch { }
        Write-SallahaLog -LogDir $script:Paths.Logs -Event 'privacy' -Data @{ answer = 'accepted'; version = $script:PrivacyVersion }
        [void](Add-SallahaAuditRecord -Path $script:Paths.Audit -EventName 'privacy-accepted' -Data @{ version = $script:PrivacyVersion })
    }
    $script:Welcome = @{ Open = $false }
    $script:N.WelcomeOverlay.Visibility = 'Collapsed'; $script:N.ContentRoot.IsEnabled = $true
    if (-not $w.ReadOnly -and $null -eq $script:CheckedAt -and -not $script:Worker) { [void](Start-SallahaWorker @{ Kind = 'checks'; Housekeeping = $script:FirstCheck; Origin = 'home' }); $script:FirstCheck = $false }
}

# ---- after a fix: "Did it work?", Undo, and the 24-hour follow-up
function Get-SallahaFixedActions {
    param($R)
    $script:FeedbackFor = $R
    $acts = @(@{ Text = (T 'feedback.yes'); Primary = $true; Action = { Submit-SallahaFeedback 'yes' } }, @{ Text = (T 'feedback.no'); Action = { Submit-SallahaFeedback 'no' } })
    if ($R.ContainsKey('Reversible') -and $R.Reversible -and @($R.Undo).Count -gt 0) { $acts += @{ Text = (T 'undo.button'); Action = { Start-SallahaUndo } } }
    return $acts
}

function Submit-SallahaFeedback {
    param([string]$Answer, [switch]$FollowUp)
    $r = $script:FeedbackFor; if ($FollowUp) { $r = $script:FollowUpFor }
    if (-not $r) { return }
    $pb = [string]$r.PlaybookId; $run = [string]$r.RunId
    $origin = $script:Page; if (@('home', 'fix') -notcontains $origin) { $origin = 'home' }
    [void](Start-SallahaWorker @{ Kind = 'feedback'; PlaybookId = $pb; RunId = $run; Answer = $Answer; FollowUp = [bool]$FollowUp; Origin = $origin; Quiet = $true })
    if ($Answer -eq 'yes' -or $Answer -eq 'ok') { Set-SallahaResultCard $origin 'success' (T 'feedback.thanks.title') (T 'feedback.thanks') }
    else {
        $script:LastResult = $r
        Set-SallahaResultCard $origin 'warning' (T 'feedback.sorry.title') (T 'feedback.sorry') '' @(@{ Text = (T 'main.ticket'); Primary = $true; Action = { Open-SallahaTicket -TopicId (Get-SallahaTopicForResult $script:LastResult) -Result $script:LastResult } })
    }
}

function Start-SallahaUndo {
    $r = $script:FeedbackFor; if (-not $r) { return }
    $origin = $script:Page; if (@('home', 'fix') -notcontains $origin) { $origin = 'home' }
    [void](Start-SallahaWorker @{ Kind = 'undo'; PlaybookId = [string]$r.PlaybookId; RunId = [string]$r.RunId; Undo = @($r.Undo); Origin = $origin })
}

function Show-SallahaFollowUp {
    param([hashtable]$F)
    $script:FollowUpFor = @{ PlaybookId = [string]$F.PlaybookId; RunId = [string]$F.RunId; State = 'Fixed' }
    Show-SallahaMain; Show-SallahaPage 'home'
    Set-SallahaResultCard 'home' 'info' (T 'followup.title') (T 'followup.text' @((T ('pb.' + [string]$F.PlaybookId)))) '' @(
        @{ Text = (T 'followup.yes'); Primary = $true; Action = { Submit-SallahaFeedback 'ok' -FollowUp } },
        @{ Text = (T 'followup.no'); Action = { Submit-SallahaFeedback 'notok' -FollowUp } })
}

# ---- "Fix it later": the consent card offers a few times; the timer runs the fix then
function Show-SallahaScheduleSlots {
    $n = $script:N; Clear-SallahaGroup 'slots'; $n.ConsentSlots.Children.Clear()
    $n.ConsentSlotsLabel.Text = (T 'schedule.pick')
    foreach ($s in (Get-SallahaScheduleSlots)) {
        $b = New-SallahaButton (T $s.Key @($s.At.ToString('HH:mm', [Globalization.CultureInfo]::InvariantCulture))) 'SecondaryBtn' (Thick 0 0 8 8)
        $b.Tag = $s.At
        Add-SallahaClick $b 'consent-slot' { param($c) Submit-SallahaSchedule ([datetime]$c.Tag) } -Group 'slots'
        [void]$n.ConsentSlots.Children.Add($b)
    }
    $n.ConsentSlotsBox.Visibility = 'Visible'
}

function Submit-SallahaSchedule {
    param([datetime]$At)
    $req = $script:Overlay.Req; if (-not $req) { return }
    $pb = [string]$req.PlaybookId
    Add-SallahaScheduledFix -Path $script:Paths.Schedule -PlaybookId $pb -At $At
    $script:ScheduledNote = @{ PlaybookId = $pb; At = $At }
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'schedule' -Data @{ playbook = $pb; at = $At.ToString('o') }
    [void](Add-SallahaAuditRecord -Path $script:Paths.Audit -EventName 'schedule' -Data @{ playbook = $pb; at = $At.ToString('o') })
    Submit-SallahaConsent 'no' 'scheduled'
}

function Invoke-SallahaScheduleTick {
    if (-not (Test-SallahaPrivacyOk)) { return }
    $due = @(Pop-SallahaDueScheduledFix -Path $script:Paths.Schedule)
    foreach ($d in ($due | Select-Object -First 1)) {
        $pb = [string]$d['playbook']
        Show-SallahaBalloon (T 'schedule.running' @((T ('pb.' + $pb))))
        Write-SallahaLog -LogDir $script:Paths.Logs -Event 'schedule-run' -Data @{ playbook = $pb }
        [void](Start-SallahaWorker @{ Kind = 'playbook'; PlaybookId = $pb; Interactive = $true; PreConsent = $true; Origin = 'home' })
    }
}

# ---- About: version, credit, privacy, diagnostics, log check
function Set-SallahaUserPref {
    # saves one personal choice (Language or Theme) in prefs.json; it is applied the next time Sallaha starts
    param([string]$Name, [string]$Value)
    $script:Prefs[$Name] = $Value
    try { Write-SallahaTextFile -Path $script:Paths.Prefs -Text ($script:Prefs | ConvertTo-Json -Depth 4) } catch { return $false }
    return $true
}

function Switch-SallahaLanguage {
    $to = 'ar-EG'; if ($script:IsRtl) { $to = 'en' }
    Show-SallahaPrefResult (Set-SallahaUserPref 'Language' $to)
}

function Switch-SallahaThemeChoice {
    $cur = [string]$script:Prefs['Theme']; if (-not $cur) { $cur = [string]$script:CfgRes.Config.Theme }
    $to = 'system'; if ($cur -eq 'system') { $to = 'light' } elseif ($cur -eq 'light') { $to = 'dark' }
    Show-SallahaPrefResult (Set-SallahaUserPref 'Theme' $to)
}

function Restart-SallahaApp {
    # the language and colours are built into the window, so a change takes effect by reopening Sallaha (about 2 s)
    if ($script:Worker -or $script:Overlay.Open) { return $false }   # never in the middle of a fix or a question
    if (-not $script:ShowEvent) { return $false }                     # test drivers run the window without the tray app
    $self = Join-Path $script:AppRoot 'Sallaha.ps1'
    if (-not (Test-Path -LiteralPath $self)) { return $false }
    $a = @('-NoProfile', '-STA', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + $self + '"'), '-Show', '-WaitForExit')
    if ($script:DryRun) { $a += '-DryRun' }
    try { Start-Process -FilePath 'powershell.exe' -ArgumentList $a -WindowStyle Hidden | Out-Null } catch { return $false }
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'restart' -Data @{ why = 'preference' }
    Exit-Sallaha
    return $true
}

function Show-SallahaPrefResult {
    param($Ok)
    $c = $script:Colors.Error; $k = 'about.pref.fail'; if ($Ok) { $c = $script:Colors.Success; $k = 'about.pref.restarting' }
    $script:N.AboutNote.Foreground = (Brush $c); $script:N.AboutNote.Text = (T $k)
    if (-not $Ok) { return }
    # let the note paint, then reopen; when a fix is running the old wording (reopen later) stays
    $t = New-Object System.Windows.Threading.DispatcherTimer; $t.Interval = [TimeSpan]::FromMilliseconds(600)
    $t.Add_Tick({ param($s, $e) $s.Stop(); Invoke-SallahaSafe 'pref-restart' { if (-not (Restart-SallahaApp)) { $script:N.AboutNote.Text = (T 'about.pref.saved') } } })
    $t.Start()
}

function Update-SallahaAbout {
    $n = $script:N
    $n.AboutName.Text = (T 'app.title')
    $ring = ''; if ($script:Ring) { $ring = '  ' + [string][char]0x00B7 + '  ' + (T 'about.ring' @($script:Ring)) }
    $n.AboutVersion.Text = ($script:Lrm + 'v' + $script:Version + $ring + $script:Lrm)
    $n.AboutText.Text = (T 'about.text')
    $n.AboutCreditName.Text = (T 'credit.by'); $n.AboutCreditRole.Text = (T 'credit.role')
    $n.AboutPrivacyTitle.Text = (T 'about.privacy'); $n.AboutPrivacyList.Children.Clear()
    foreach ($l in (Get-SallahaPrivacyLines)) { [void]$n.AboutPrivacyList.Children.Add((New-SallahaBullet $l.T $l.G $l.C)) }
    $n.AboutToolsTitle.Text = (T 'about.tools')
    Clear-SallahaGroup 'about'; $n.AboutActions.Children.Clear()
    foreach ($a in @(@{ K = 'about.copyDiag'; Primary = $true; Do = { Start-SallahaDiagnostics } }, @{ K = 'about.privacyNotice'; Do = { Open-SallahaWelcome -Step 2 -ReadOnly } },
                     @{ K = 'about.verifyLog'; Do = { Test-SallahaAuditUi } },
                     @{ K = 'about.lang.switch'; Do = { Switch-SallahaLanguage } }, @{ K = 'about.theme.btn'; Do = { Switch-SallahaThemeChoice } }, @{ K = 'about.openLogs'; Do = { if (Test-Path $script:Paths.Logs) { Start-Process explorer.exe -ArgumentList ('"' + $script:Paths.Logs + '"') } } })) {
        $st = 'SecondaryBtn'; if ($a.Primary) { $st = 'PrimaryBtn' }
        $b = New-SallahaButton (T $a.K) $st (Thick 0 0 10 10); $b.Tag = $a.Do
        Add-SallahaClick $b ('about-' + $a.K) { param($c) & $c.Tag } -Group 'about'
        [void]$n.AboutActions.Children.Add($b)
    }
    $n.AboutNote.Text = (T 'about.note')
}

function Test-SallahaAuditUi {
    $r = Test-SallahaAuditChain -Path $script:Paths.Audit
    $script:N.AboutNote.Text = $(if ($r.Ok) { T 'about.log.ok' @($r.Count) } else { T 'about.log.bad' @($r.BrokenAt, $r.Reason) })
    $script:N.AboutNote.Foreground = (Brush $(if ($r.Ok) { $script:Colors.Success } else { $script:Colors.Error }))
}

function Start-SallahaDiagnostics { [void](Start-SallahaWorker @{ Kind = 'diagnostics'; Origin = 'about'; Quiet = $true }) }

function Show-SallahaDiagnostics {
    param([hashtable]$Snapshot, [string]$Origin = 'about')
    $act = $null; try { $act = Get-SallahaActivity } catch { }
    $recent = @(); if ($act) { $recent = @($act.Runs | Select-Object -First 8 | ForEach-Object { @{ When = $_.Time.ToString('yyyy-MM-dd HH:mm', [Globalization.CultureInfo]::InvariantCulture); Playbook = [string]$_.Playbook; State = [string]$_.State } }) }
    $txt = New-SallahaDiagnosticsText -Version $script:Version -Config $script:CfgRes.Config -Health $script:Health -Findings @($script:Findings) -Snapshot $Snapshot -Recent $recent -Ring $script:Ring
    $n = $script:N
    $copied = $false; try { [System.Windows.Clipboard]::SetText($txt); $copied = $true } catch { }
    if ($Origin -eq 'home') {
        # from Home: copy and confirm in place (the About page is not opened)
        $n.HomeCopyNote.Foreground = (Brush $script:Colors.Muted)
        $n.HomeCopyNote.Text = (T $(if ($copied) { 'home.copied' } else { 'home.copy.fail' }))
        Write-SallahaLog -LogDir $script:Paths.Logs -Event 'diagnostics' -Data @{ copied = $copied; lines = @($txt -split "`r`n").Count; from = 'home' }
        return
    }
    $n.AboutDiag.Text = $txt; $n.AboutDiag.Visibility = 'Visible'; $n.AboutDiagTitle.Text = (T 'about.diag'); $n.AboutDiagTitle.Visibility = 'Visible'
    $n.AboutNote.Foreground = (Brush $script:Colors.Muted)
    $n.AboutNote.Text = (T $(if ($copied) { 'about.diag.copied' } else { 'about.diag.nocopy' }))
    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'diagnostics' -Data @{ copied = $copied; lines = @($txt -split "`r`n").Count }
}

# ---- offline requests (saved while IT could not be reached)
function Update-SallahaQueueList {
    $n = $script:N; Clear-SallahaGroup 'queue'; $n.ActQueue.Children.Clear()
    $items = @(Read-SallahaQueue -Path $script:Paths.Queue)
    $n.ActQueueTitle.Visibility = $(if ($items.Count) { 'Visible' } else { 'Collapsed' }); $n.ActQueueTitle.Text = (T 'queue.title')
    foreach ($q in $items) {
        $title = [string]$q['TopicId']; Use-SallahaData; if ($script:Tickets.Topics.ContainsKey($title)) { $title = (L $script:Tickets.Topics[$title]['title']) }
        $when = ''; try { $when = (ConvertTo-SallahaDate $q['SavedAt']).ToString('d MMM HH:mm', [Globalization.CultureInfo]::InvariantCulture) } catch { }
        $sp = New-Object System.Windows.Controls.WrapPanel
        $send = New-SallahaButton (T 'queue.send') 'PrimaryBtn' (Thick 0 0 8 0); $send.Tag = $q
        Add-SallahaClick $send 'queue-send' { param($c) $q0 = $c.Tag; [void](Remove-SallahaQueuedRequest -Path $script:Paths.Queue -Id ([string]$q0['Id'])); $pre = @{}; if ($q0['Values'] -is [hashtable]) { $pre = $q0['Values'] }; Open-SallahaTicket -TopicId ([string]$q0['TopicId']) -Prefill $pre -Description ([string]$q0['Description']) -Result $null } -Group 'queue'
        $del = New-SallahaButton (T 'queue.delete') 'SecondaryBtn'; $del.Tag = [string]$q['Id']
        Add-SallahaClick $del 'queue-delete' { param($c) [void](Remove-SallahaQueuedRequest -Path $script:Paths.Queue -Id ([string]$c.Tag)); Update-SallahaQueueList } -Group 'queue'
        [void]$sp.Children.Add($send); [void]$sp.Children.Add($del)
        $row = New-SallahaRow 0xE896 $title (T 'queue.saved' @($when)) $sp '#FFF3D6' '#9A6700'
        $row.IsHitTestVisible = $true
        [void]$n.ActQueue.Children.Add($row)
    }
}

# ---- IT console (IT staff only)
function Update-SallahaIt {
    $n = $script:N
    $n.ItIntro.Text = (T 'it.intro'); $n.ItSitesTitle.Text = (T 'it.sites'); $n.ItRepeatTitle.Text = (T 'it.repeat'); $n.ItIdeasTitle.Text = (T 'it.ideas'); $n.ItReportsTitle.Text = (T 'it.reports')
    Clear-SallahaGroup 'it-actions'; $n.ItActions.Children.Clear()
    foreach ($a in @(@{ K = 'it.weekly'; P = 'weekly' }, @{ K = 'it.monthly'; P = 'monthly' })) {
        $b = New-SallahaButton (T $a.K) 'PrimaryBtn' (Thick 0 0 10 10); $b.Tag = $a.P
        Add-SallahaClick $b 'it-report' { param($c) $script:N.ItStatus.Text = (T 'it.building'); [void](Start-SallahaWorker @{ Kind = 'report'; Period = [string]$c.Tag; Origin = 'it'; Quiet = $true }) } -Group 'it-actions'
        [void]$n.ItActions.Children.Add($b)
    }
    $rb = New-SallahaButton (T 'it.refresh') 'SecondaryBtn' (Thick 0 0 10 10)
    Add-SallahaClick $rb 'it-refresh' { param($c) Update-SallahaIt } -Group 'it-actions'
    [void]$n.ItActions.Children.Add($rb)
    if (-not [string]$script:CfgRes.Config.StatsSharePath) { $n.ItStatus.Text = (T 'it.nostats'); return }
    $n.ItStatus.Text = (T 'it.loading')
    [void](Start-SallahaWorker @{ Kind = 'itstats'; Days = 7; Origin = 'it'; Quiet = $true })
}

function New-SallahaKpi {
    param([string]$Value, [string]$Label, [string]$Accent = '')
    $b = New-Object System.Windows.Controls.Border; $b.Style = $script:Win.FindResource('CardBox'); $b.Margin = (Thick 0 0 10 0)
    if ($Accent) { $b.BorderBrush = (Brush $Accent -Surface); $b.BorderThickness = (Thick 0 0 0 3) }
    $sp = New-Object System.Windows.Controls.StackPanel
    [void]$sp.Children.Add((New-SallahaText $Value 28 $script:Colors.Navy -Semi)); [void]$sp.Children.Add((New-SallahaText $Label 12.5 $script:Colors.Muted -Wrap))
    $b.Child = $sp; return $b
}

function Show-SallahaItStats {
    param([hashtable]$S, [int]$Days = 7)
    $n = $script:N; $inv = [Globalization.CultureInfo]::InvariantCulture
    $n.ItKpis.Children.Clear()
    [void]$n.ItKpis.Children.Add((New-SallahaKpi ($S.HoursReturned.ToString('0.0', $inv) + ' h') (T 'it.kpi.hours') '#E0A200'))
    [void]$n.ItKpis.Children.Add((New-SallahaKpi ([string]$S.Fixed) (T 'it.kpi.fixed')))
    [void]$n.ItKpis.Children.Add((New-SallahaKpi ([string]$S.Failed) (T 'it.kpi.failed')))
    [void]$n.ItKpis.Children.Add((New-SallahaKpi ([string]$S.Tickets) (T 'it.kpi.tickets')))
    $n.ItFormula.Text = (T 'it.formula' @($S.Fixed, $S.DefaultMinutes, $S.HoursReturned.ToString('0.0', $inv), $Days, $S.Hosts))
    $n.ItAlerts.Children.Clear()
    foreach ($o in @($S.Outages)) {
        $bx = New-Object System.Windows.Controls.Border; $bx.Background = (Brush '#FDECEC' -Surface); $bx.CornerRadius = 6; $bx.Padding = (Thick 12 8 12 8); $bx.Margin = (Thick 0 6 0 0)
        $bx.Child = (New-SallahaText (T 'it.outage' @($o.Problem, $o.Hosts, $o.Start.ToString('d MMM HH:mm', $inv))) 13.5 $script:Colors.Error -Semi -Wrap)
        [void]$n.ItAlerts.Children.Add($bx)
    }
    $n.ItSites.Children.Clear()
    foreach ($k in $S.BySite.Keys) {
        $v = $S.BySite[$k]
        $tile = New-Object System.Windows.Controls.Border; $tile.Style = $script:Win.FindResource('CardBox'); $tile.Width = 190; $tile.Margin = (Thick 0 0 10 10)
        $bad = ($v.Failed -gt 0 -and $v.Failed -ge [math]::Max(1, $v.Fixed / 4))
        $tile.BorderBrush = (Brush $(if ($bad) { $script:Colors.Warning } else { '#D6DFEA' }) -Surface); $tile.BorderThickness = (Thick 0 0 0 3)
        $sp = New-Object System.Windows.Controls.StackPanel
        [void]$sp.Children.Add((New-SallahaText $k 14.5 '' -Semi)); [void]$sp.Children.Add((New-SallahaText (T 'it.site.line' @($v.Hosts, $v.Fixed, $v.Failed, $v.Tickets)) 12 $script:Colors.Muted -Wrap))
        $tile.Child = $sp; [void]$n.ItSites.Children.Add($tile)
    }
    if ($S.BySite.Count -eq 0) { [void]$n.ItSites.Children.Add((New-SallahaText (T 'it.none') 13 $script:Colors.Muted)) }
    $n.ItRepeat.Children.Clear()
    foreach ($r in @($S.Repeat | Select-Object -First 10)) { [void]$n.ItRepeat.Children.Add((New-SallahaText (T 'it.repeat.line' @($r.Host, $r.Problem, $r.Count)) 13.5 '' -Wrap (Thick 0 2 0 2))) }
    if (@($S.Repeat).Count -eq 0) { [void]$n.ItRepeat.Children.Add((New-SallahaText (T 'it.none') 13 $script:Colors.Muted)) }
    Clear-SallahaGroup 'it-ideas'; $n.ItIdeas.Children.Clear()
    foreach ($i in @($S.Ideas)) {
        $tpl = @($script:NoCodeTemplates | Where-Object { @($_.Topics) -contains [string]$i.Topic }) | Select-Object -First 1
        $tr = $null
        if ($tpl) { $tr = New-SallahaButton (T 'it.approve' @((L $tpl.Title))) 'PrimaryBtn'; $tr.Tag = $tpl.File
            Add-SallahaClick $tr 'it-approve' { param($c) $script:N.ItStatus.Text = (T 'it.approving'); [void](Start-SallahaWorker @{ Kind = 'approve'; Template = [string]$c.Tag; Origin = 'it'; Quiet = $true }) } -Group 'it-ideas' }
        else { $tr = New-SallahaText (T 'it.idea.none') 12 $script:Colors.Muted }
        [void]$n.ItIdeas.Children.Add((New-SallahaRow 0xE945 (T 'it.idea' @($i.Topic, $i.Tickets)) (T 'it.idea.hint') $tr '#FFF3D6' '#9A6700'))
    }
    if (@($S.Ideas).Count -eq 0) { [void]$n.ItIdeas.Children.Add((New-SallahaText (T 'it.ideas.none') 13 $script:Colors.Muted)) }
    $n.ItStatus.Text = (T 'it.loaded' @($S.Records, $S.Hosts, $Days))
}

function Start-SallahaUpdate {
    param([hashtable]$Plan)
    if ($script:UpdateStarted -or $script:Overlay.Open -or $script:Busy) { return }
    $script:UpdateStarted = $true
    try {
        $tmp = Join-Path ([IO.Path]::GetTempPath()) ('Sallaha-update-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
        [void](New-Item -ItemType Directory -Path $tmp -Force)
        foreach ($f in @('Sallaha.Update.ps1', 'src\Sallaha.Core.psm1', 'src\Sallaha.Ops.psm1')) { Copy-Item -LiteralPath (Join-Path $script:AppRoot $f) -Destination (Join-Path $tmp (Split-Path -Leaf $f)) -Force }
        Write-SallahaLog -LogDir $script:Paths.Logs -Event 'update-launch' -Data @{ action = [string]$Plan.Action; version = [string]$Plan.Version }
        Show-SallahaBalloon (T 'update.running' @([string]$Plan.Version))
        Start-Process -FilePath 'powershell.exe' -WindowStyle Hidden -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', ('"' + (Join-Path $tmp 'Sallaha.Update.ps1') + '"'),
            '-Source', ('"' + [string]$Plan.Source + '"'), '-Program', ('"' + $script:AppRoot + '"'), '-Version', [string]$Plan.Version, '-CoreModule', ('"' + (Join-Path $tmp 'Sallaha.Core.psm1') + '"'))
    } catch { Write-SallahaLog -LogDir $script:Paths.Logs -Event 'update-launch-failed' -Level 'error' -Data @{ error = $_.Exception.Message } }
}

# ================================================================ start
function Set-SallahaTexts {
    $n = $script:N
    $n.BrandGlyph.Text = (G $script:Glyphs.brand); $n.BrandName.Text = (T 'app.title')
    $n.NavTrust.Text = (T 'nav.trust.short'); $n.PageCaption.Text = (T 'home.caption')
    foreach ($k in $script:Pages.Keys) { $p = $script:Pages[$k]; $n[$p.Nav + 'Text'].Text = (T $p.Short); $n[$p.Nav + 'Icon'].Text = (G $p.Icon); [System.Windows.Automation.AutomationProperties]::SetName($n[$p.Nav], (T $p.Key)) }
    if ($script:DryRun) { $n.DryRunBadge.Text = (T 'ui.dryrun'); $n.DryRunBadge.Visibility = 'Visible' }
    $n.HeroCheckText.Text = (T 'home.checkAgain'); $n.AskTitle.Text = (T 'home.ask.placeholder'); $n.AskGoText.Text = (T 'main.input.go'); $n.AskHint.Text = ''; $n.HomeQ.Text = (T 'home.q'); $n.HomeTicketText.Text = (T 'home.ticket'); $n.HomeCopyText.Text = (T 'home.copy'); $n.HomeQSub.Text = (T 'home.ask.hint2')
    $n.AskSpark.Text = (G $script:Glyphs.spark); $n.QuickTitle.Text = (T 'home.quick'); $n.QuickAllText.Text = (T 'home.quick.all')
    [System.Windows.Automation.AutomationProperties]::SetName($n.AskBox, (T 'main.input.label'))
    $n.NeedsTitle.Text = (T 'home.needs')
    $n.FixIntro.Text = (T 'fix.intro')
    $n.AskIntro.Text = (T $(if (Test-SallahaPortalMode) { 'ask.intro.portal' } else { 'ask.intro' })); $n.AskTopicsTitle.Text = (T 'ask.topics'); $n.AskMyReqTitle.Text = (T 'req.title'); $n.AskMyReqHint.Text = (T 'req.hint'); $n.AskDescLabel.Text = (T 'ticket.dialog.description'); $n.AskPrivacy.Text = (T $(if (Test-SallahaPortalMode) { 'ticket.dialog.privacy.portal' } else { 'ticket.dialog.privacy' }))
    $n.AskSendText.Text = (T $(if (Test-SallahaPortalMode) { 'ticket.dialog.send.portal' } else { 'ticket.dialog.send' })); $n.AskConfirmNoText.Text = (T 'ticket.dialog.cancel'); $n.AskConfirmYesText.Text = (T 'ask.recent.send')
    $n.HelpIntro.Text = (T 'help.intro'); $n.HelpSearchHint.Text = (T 'help.search'); $n.HelpNone.Text = (T 'help.none'); $n.HelpBackText.Text = (T 'act.back')
    [System.Windows.Automation.AutomationProperties]::SetName($n.HelpSearch, (T 'help.search'))
    $n.ActIntro.Text = (T 'activity.intro'); $n.ActFixesLbl.Text = (T 'activity.fixes'); $n.ActSavedLbl.Text = (T 'activity.saved'); $n.ActTicketsLbl.Text = (T 'activity.tickets'); $n.ActRunsTitle.Text = (T 'activity.fixedRecent')
    $n.ConsentNoText.Text = (T 'consent.no'); $n.ConsentYesText.Text = (T 'consent.yes')
    $ini = Get-SallahaInitials (T 'credit.by'); $n.AboutCreditInit.Text = $ini; $n.HomeSignInit.Text = $ini; $n.HomeSignName.Text = (T 'credit.by'); $n.HomeSignRole.Text = (T 'credit.role')
    [System.Windows.Automation.AutomationProperties]::SetName($n.HomeSign, ((T 'credit.by') + ', ' + (T 'credit.role')))
    [System.Windows.Automation.AutomationProperties]::SetName($n.ConsentNo, (T 'consent.no')); [System.Windows.Automation.AutomationProperties]::SetName($n.ConsentYes, (T 'consent.yes'))
}

function Register-SallahaHandlers {
    $n = $script:N
    foreach ($k in $script:Pages.Keys) { $n[$script:Pages[$k].Nav].Tag = $k; Add-SallahaClick $n[$script:Pages[$k].Nav] 'nav' { param($c) Show-SallahaPage ([string]$c.Tag) } -Nav }
    Add-SallahaClick $n.HeroCheck 'check-now' { param($c) [void](Start-SallahaWorker @{ Kind = 'checks'; Housekeeping = $false; Origin = 'home' }) }
    Add-SallahaClick $n.AskGo 'go' { param($c) Invoke-SallahaSafe 'go' { Invoke-SallahaText } -Private }
    Add-SallahaClick $n.HomeTicket 'home-ticket' { param($c) Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-needs' -Data @{ kind = 'ticket'; arg = 'other'; from = 'home-link' }; $script:LastUserText = ''; Open-SallahaTicket -TopicId 'other' -Description '' -Result $null }
    Add-SallahaClick $n.HomeCopy 'home-copy' { param($c) $script:N.HomeCopyNote.Text = ''; [void](Start-SallahaWorker @{ Kind = 'diagnostics'; Origin = 'home'; Quiet = $true }) }
    Add-SallahaClick $n.HeroPrimary 'hero-action' { param($c) Invoke-SallahaHeroAction }
    Add-SallahaClick $n.QuickAll 'quick-all' { param($c) Show-SallahaPage 'fix' } -Nav
    Add-SallahaClick $n.AskSend 'ask-send' { param($c) Invoke-SallahaSafe 'ask-send' { Submit-SallahaAsk } -Private }
    Add-SallahaClick $n.AskConfirmYes 'ask-confirm-yes' { param($c) Invoke-SallahaSafe 'ask-send' {
        if ($script:Ask.ConfirmKind -eq 'known') { $script:Ask.KnownOk = $true; $script:N.AskConfirm.Visibility = 'Collapsed'; Submit-SallahaAsk } else { Submit-SallahaAsk -Confirmed } } -Private }
    Add-SallahaClick $n.ConsentLater 'consent-later' { param($c) Show-SallahaScheduleSlots }
    Add-SallahaClick $n.WelcomeNext 'welcome-next' { param($c) Submit-SallahaWelcome 'next' }
    Add-SallahaClick $n.WelcomeAlt 'welcome-alt' { param($c) Submit-SallahaWelcome 'alt' }
    Add-SallahaClick $n.AskConfirmNo 'ask-confirm-no' { param($c) $script:N.AskConfirm.Visibility = 'Collapsed' }
    Add-SallahaClick $n.HelpBack 'help-back' { param($c) Update-SallahaHelpList } -Nav
    Add-SallahaClick $n.ConsentNo 'consent-no' { param($c) Submit-SallahaConsent 'no' }
    Add-SallahaClick $n.ConsentYes 'consent-yes' { param($c) Submit-SallahaConsent 'yes' }
    $n.Toast.Add_MouseLeftButtonUp({ param($s, $e) Invoke-SallahaSafe 'toast' { $script:N.Toast.Visibility = 'Collapsed'; if ($script:ToastGoTo) { Show-SallahaPage $script:ToastGoTo } } })
    $n.AskBox.Add_KeyDown({ param($s, $e) if ($e.Key -eq [System.Windows.Input.Key]::Return) { $e.Handled = $true; if (-not $script:Busy) { Invoke-SallahaSafe 'enter' { Invoke-SallahaText } -Private } } })
    # Arabic input reads from the right, English from the left: the first letter decides
    $n.AskBox.Add_TextChanged({ param($s, $e) Invoke-SallahaSafe 'input-dir' {
        $m = [regex]::Match($s.Text, '[A-Za-z\u0600-\u06FF]'); $want = $script:Win.FlowDirection
        if ($m.Success) { if ($m.Value -match '[\u0600-\u06FF]') { $want = 'RightToLeft' } else { $want = 'LeftToRight' } }
        if ([string]$s.FlowDirection -ne [string]$want) { $s.FlowDirection = $want }
        $script:N.AskTitle.Visibility = $(if ($s.Text) { 'Hidden' } else { 'Visible' }) } -Private })
    $n.AskDesc.Add_TextChanged({ param($s, $e) Invoke-SallahaSafe 'desc-dir' {
        $m = [regex]::Match($s.Text, '[A-Za-z\u0600-\u06FF]')
        if ($m.Success) { $want = 'LeftToRight'; if ($m.Value -match '[\u0600-\u06FF]') { $want = 'RightToLeft' }; if ([string]$s.FlowDirection -ne $want) { $s.FlowDirection = $want } } } -Private })
    $n.HelpSearch.Add_TextChanged({ param($s, $e) Invoke-SallahaSafe 'help-search' {
        $script:N.HelpSearchHint.Visibility = $(if ($s.Text) { 'Collapsed' } else { 'Visible' }); Update-SallahaHelpList } -Private })
    $script:Win.Add_Closing({ param($s, $e)
        if ($script:Exiting) { return }
        $e.Cancel = $true   # a closed WPF window cannot be shown again: the X hides it to the tray
        Invoke-SallahaSafe 'closing' { if ($script:Overlay.Open) { Submit-SallahaConsent 'no' 'window-closed' }; Save-SallahaPlacement; $script:Win.Hide() } })
    $script:Win.Add_Activated({ Invoke-SallahaSafe 'activated' { Update-SallahaHero } })
}

function Start-SallahaUI {
    param([Parameter(Mandatory)][string]$AppRoot, [Parameter(Mandatory)][hashtable]$Paths, [Parameter(Mandatory)][hashtable]$CfgRes,
          [Parameter(Mandatory)][hashtable]$Strings, [Parameter(Mandatory)][hashtable]$StringsEn,
          [System.Threading.EventWaitHandle]$ShowEvent, [System.Threading.EventWaitHandle]$StopEvent, [switch]$DryRun, [switch]$Show)
    $script:T0 = Get-Date; $script:Marks = [ordered]@{}
    $script:TUi = 0; try { $script:TUi = [int]((Get-Date) - [System.Diagnostics.Process]::GetCurrentProcess().StartTime).TotalMilliseconds } catch { }
    Initialize-SallahaWpf
    [System.Windows.Forms.Application]::EnableVisualStyles()
    $script:AppRoot = $AppRoot; $script:Paths = $Paths; $script:CfgRes = $CfgRes; $script:Strings = $Strings; $script:StringsEn = $StringsEn
    $script:ShowEvent = $ShowEvent; $script:StopEvent = $StopEvent; $script:DryRun = [bool]$DryRun
    Set-SallahaMark 'wpf-loaded'
    $script:DataReady = $false
    try { $st0 = Read-SallahaState -Path $Paths.State; if ($st0.ContainsKey('Password') -and $st0.Password -is [hashtable] -and $st0.Password.Expires) {
            $e0 = ConvertTo-SallahaDate $st0.Password.Expires; $script:PasswordInfo = @{ Days = [math]::Round(($e0 - (Get-Date)).TotalDays, 1); MustChange = [bool]$st0.Password.MustChange } } } catch { }
    $script:IsRtl = ($CfgRes.Config.Language -eq 'ar-EG')
    try { $script:Theme = Resolve-SallahaTheme ([string]$CfgRes.Config.Theme) } catch { $script:Theme = 'light' }
    try { $script:Version = [string](Read-SallahaJson -Path (Join-Path $AppRoot 'version.json')).version } catch { }
    $script:Prefs = Read-SallahaPrefs
    $script:NoCodeTemplates = @()
    try { foreach ($tf in @(Get-ChildItem -LiteralPath (Join-Path $AppRoot 'config\nocode') -Filter 'nc.*.json' -File -ErrorAction SilentlyContinue)) {
            $td = Read-SallahaJson -Path $tf.FullName; $script:NoCodeTemplates += @{ Id = [string]$td['id']; Title = $td['title']; Topics = @($td['topics']); File = $tf.Name } } } catch { }
    $script:WorkerScript = [System.IO.File]::ReadAllText((Join-Path $AppRoot 'src\Sallaha.Worker.ps1'), [System.Text.Encoding]::UTF8)
    Set-SallahaMark 'config-files'

    # tray first, so the user sees Sallaha even while the window is being built
    $script:Tray = New-Object System.Windows.Forms.NotifyIcon
    try {
        $script:Tray.Icon = New-SallahaIcon; $script:Tray.Text = (T 'tray.tooltip'); $script:Tray.Visible = $true
        Set-SallahaMark 'tray'

        $w = New-SallahaWpfWindow $AppRoot
        Set-SallahaMark 'xaml'
        $script:Win = $w.Window; $script:N = $w.Names
        $script:Win.Title = (T 'app.title')
        try { $script:Win.Icon = [System.Windows.Interop.Imaging]::CreateBitmapSourceFromHIcon($script:Tray.Icon.Handle, [System.Windows.Int32Rect]::Empty, [System.Windows.Media.Imaging.BitmapSizeOptions]::FromEmptyOptions()) } catch { }
        if ($script:IsRtl) { $script:Win.FlowDirection = 'RightToLeft' }
        $script:Dispatcher = $script:Win.Dispatcher
        $script:Dispatcher.Add_UnhandledException({ param($s, $e)
            try {
                $ex = $e.Exception; $cmd = ''; try { $cmd = [string]$ex.CommandName } catch { }
                $at = ''; try { $at = [string]$ex.ErrorRecord.InvocationInfo.PositionMessage } catch { }
                if ($at.Length -gt 300) { $at = $at.Substring(0, 300) }
                Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-error' -Level 'error' -Data @{ where = 'dispatcher'; type = $ex.GetType().FullName; hresult = $ex.HResult; command = $cmd; at = $at }
            } catch { }
            $e.Handled = $true })
        # high DPI / small screens: never ask for more room than the work area has (125-200 % scaling on 1080p panels)
        try { $wa0 = [System.Windows.SystemParameters]::WorkArea; $script:Win.MinWidth = [math]::Min($script:Win.MinWidth, $wa0.Width); $script:Win.MinHeight = [math]::Min($script:Win.MinHeight, $wa0.Height) } catch { }
        Restore-SallahaPlacement
        Set-SallahaTexts
        Set-SallahaMark 'texts'
        New-SallahaResultArea 'home' $script:N.HomeResultHost
        New-SallahaResultArea 'fix' $script:N.FixResultHost
        New-SallahaResultArea 'ask' $script:N.AskResultHost
        Register-SallahaHandlers
        Update-SallahaQuick
        Set-SallahaMark 'handlers'
        Show-SallahaPage 'home'   # the Fix rows and the Ask IT topics are built on first visit (faster start)
        $script:TBuilt = [int]((Get-Date) - $script:T0).TotalMilliseconds

        $script:ToastTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:ToastTimer.Interval = [TimeSpan]::FromSeconds(7)
        $script:ToastTimer.Add_Tick({ $script:ToastTimer.Stop(); $script:N.Toast.Visibility = 'Collapsed' })

        # ---- tray menu
        $menu = New-Object System.Windows.Forms.ContextMenuStrip
        if ($script:IsRtl) { $menu.RightToLeft = 'Yes' }
        [void]$menu.Items.Add((T 'menu.open'), $null, { Invoke-SallahaSafe 'menu-open' { Show-SallahaMain } })
        [void]$menu.Items.Add((T 'menu.newRequest'), $null, { Invoke-SallahaSafe 'menu-ticket' { if ($script:Overlay.Open) { Show-SallahaMain; return }; $script:LastResult = $null; Open-SallahaTicket -TopicId '' -Description '' -Result $null } })
        [void]$menu.Items.Add((T 'menu.check'), $null, { Invoke-SallahaSafe 'menu-check' { if ($script:Overlay.Open) { Show-SallahaMain; return }; [void](Start-SallahaWorker @{ Kind = 'checks'; Housekeeping = $false; Origin = 'home' }) } })
        [void]$menu.Items.Add((T 'menu.logs'), $null, { if (Test-Path $script:Paths.Logs) { Start-Process explorer.exe -ArgumentList ('"' + $script:Paths.Logs + '"') } })
        [void]$menu.Items.Add('-')
        [void]$menu.Items.Add((T 'menu.exit'), $null, { Invoke-SallahaSafe 'menu-exit' { Exit-Sallaha } })
        $script:Tray.ContextMenuStrip = $menu
        $script:Tray.Add_MouseClick({ param($s, $e) if ($e.Button -eq 'Left') { Invoke-SallahaSafe 'tray-click' { Show-SallahaMain } } })
        $script:Tray.Add_BalloonTipClicked({ Invoke-SallahaSafe 'balloon' {
            if ($script:PendingFollowUp) { $f0 = $script:PendingFollowUp; $script:PendingFollowUp = $null; Show-SallahaFollowUp $f0; return }
            if ($script:PendingQueue) { $script:PendingQueue = $false; Show-SallahaMain; Show-SallahaPage 'activity'; return }
            if ($script:PendingHowTo) { $h0 = $script:PendingHowTo; $script:PendingHowTo = $null; Show-SallahaMain; Show-SallahaSteps $h0; return }
            if ($script:PendingTicketResult) { $r = $script:PendingTicketResult; $script:PendingTicketResult = $null; Open-SallahaTicket -TopicId (Get-SallahaTopicForResult $r) -Result $r; return }
            if ($script:PendingNotifyPlaybook) { $id = $script:PendingNotifyPlaybook; $script:PendingNotifyPlaybook = $null; Invoke-SallahaPlaybookUI $id 'home' } } })

        # ---- UI pump: consent requests, show requests, worker completion (250 ms)
        $script:Pump = New-Object System.Windows.Threading.DispatcherTimer; $script:Pump.Interval = [TimeSpan]::FromMilliseconds(250)
        $script:Pump.Add_Tick({
            try {
                $req = $script:Sync.ConsentRequest
                if ($script:Overlay.Open -and -not [object]::ReferenceEquals($req, $script:Overlay.Req)) {
                    Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-consent' -Data @{ playbook = [string]$script:Overlay.Req.PlaybookId; answer = 'timeout' }
                    Close-SallahaConsent   # the worker timed out and moved on: nothing is written
                }
                if ($req -and -not $script:Overlay.Open -and -not $script:Welcome.Open -and -not [object]::ReferenceEquals($req, $script:LastConsentReq)) { $script:LastConsentReq = $req; Open-SallahaConsent $req }
                if ($script:StopEvent -and $script:StopEvent.WaitOne(0)) { Write-SallahaLog -LogDir $script:Paths.Logs -Event 'stop-requested'; Exit-Sallaha; return }
                if ($script:ShowEvent -and $script:ShowEvent.WaitOne(0)) { Show-SallahaMain }
                Step-SallahaWorker
                if ($script:Worker -and (($script:Worker.Handle -and $script:Worker.Handle.IsCompleted) -or $script:Worker.Failed)) { Complete-SallahaWorker }
                if (-not $script:Worker -and $script:PendingJob) { $j = $script:PendingJob; $script:PendingJob = $null; [void](Start-SallahaWorker $j) }
                elseif ($script:Worker -and ((Get-Date) - $script:Worker.Started).TotalMinutes -gt 15) {
                    try { $script:Worker.PS.Stop() } catch { }; Stop-SallahaWorkerObjects; Set-SallahaBusy $false; Update-SallahaHero   # hard timeout
                }
            } catch { Write-SallahaLog -LogDir $script:Paths.Logs -Event 'ui-error' -Level 'error' -Data @{ where = 'pump'; type = $_.Exception.GetType().FullName; error = $_.Exception.Message } }
        })
        $script:Pump.Start()

        # ---- proactive checks (first run after 2 minutes so login stays fast; opening the window checks earlier)
        $script:ChecksTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:ChecksTimer.Interval = [TimeSpan]::FromMinutes(2)
        $script:ChecksTimer.Add_Tick({
            $script:ChecksTimer.Interval = [TimeSpan]::FromMinutes([int]$script:CfgRes.Config.CheckIntervalMinutes)
            Invoke-SallahaSafe 'checks-timer' {
                if ((Get-Date) -lt $script:PausedUntil) { return }
                if (-not $script:Worker) { [void](Start-SallahaWorker @{ Kind = 'checks'; Housekeeping = $script:FirstCheck; Origin = 'home' }); $script:FirstCheck = $false }
            }
        })
        $script:ChecksTimer.Start()

        # warm the matcher's term cache once, shortly after start
        $script:WarmTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:WarmTimer.Interval = [TimeSpan]::FromSeconds(4)
        $script:WarmTimer.Add_Tick({ $script:WarmTimer.Stop(); Invoke-SallahaSafe 'warm' { Use-SallahaData; [void](Find-SallahaIntent -Text 'warm up' -Vocab $script:Vocab -Tickets $script:Tickets.Topics -HowTo $script:HowTo.Items) } })
        $script:WarmTimer.Start()

        # scheduled fixes ("fix it later"): checked every minute
        $script:ScheduleTimer = New-Object System.Windows.Threading.DispatcherTimer; $script:ScheduleTimer.Interval = [TimeSpan]::FromSeconds(60)
        $script:ScheduleTimer.Add_Tick({ Invoke-SallahaSafe 'schedule-timer' { Invoke-SallahaScheduleTick } })
        $script:ScheduleTimer.Start()

        [void]$script:Win.Dispatcher.BeginInvoke([System.Windows.Threading.DispatcherPriority]::Background, [Action]{ Invoke-SallahaSafe 'data' { Initialize-SallahaData; Set-SallahaMark 'data' } })
        # the updater (and IT's health checks) wait for this marker: the window was built and the loop is about to run
        try { Write-SallahaTextFile -Path (Join-Path $Paths.Data 'ready.json') -Text ((@{ version = $script:Version; at = (Get-Date).ToString('o'); theme = $script:Theme }) | ConvertTo-Json) } catch { }
        if (-not (Test-SallahaPrivacyOk)) { Show-SallahaMain; Open-SallahaWelcome }
        elseif ($Show) { Show-SallahaMain }
        if (-not $script:CfgRes.Valid) { Show-SallahaBalloon 'Sallaha: config error, running in dry-run mode. See logs.' 'Warning' }
        [System.Windows.Threading.Dispatcher]::Run()
    } finally {
        try { $script:Pump.Stop(); $script:ChecksTimer.Stop(); $script:ScheduleTimer.Stop() } catch { }
        try { $script:Tray.Visible = $false; $script:Tray.Dispose() } catch { }   # no ghost tray icon, also when start-up failed
    }
}


Export-ModuleMember -Function Start-SallahaUI, Test-SallahaWpf, Get-SallahaUiState, Invoke-SallahaUiAction, Save-SallahaWindowImage,
    Invoke-SallahaText, Show-SallahaSteps, Open-SallahaTicket, Invoke-SallahaPlaybookUI, Show-SallahaPage
