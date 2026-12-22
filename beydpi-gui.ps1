# BEYDPI arayüzü (WPF). Tüm işlemleri beydpi.ps1'e yaptırır; burada sadece görünüm var.
# https://github.com/skeeyee404/BEYDPI  (MIT)
param([switch]$NoElevate)

$ErrorActionPreference = 'Stop'
$Version = '2.4.0'
$Dir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$Main    = Join-Path $Dir 'beydpi.ps1'
$LogFile = Join-Path $Dir 'beydpi.log'
$Report  = Join-Path $Dir 'beydpi-rapor.txt'
$Repo    = 'https://github.com/skeeyee404/BEYDPI'

$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin -and -not $NoElevate) {
    # hosts, DNS kuralı ve zamanlanmış görev için yönetici izni gerekli
    Start-Process powershell.exe -Verb RunAs -WindowStyle Hidden `
        -ArgumentList "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$($MyInvocation.MyCommand.Path)`""
    exit
}

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase

[xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="BEYDPI" Width="900" Height="640" WindowStartupLocation="CenterScreen"
        WindowStyle="None" AllowsTransparency="True" Background="Transparent" ResizeMode="CanMinimize"
        FontFamily="Segoe UI" FontSize="14" UseLayoutRounding="True" TextOptions.TextFormattingMode="Display">
  <Window.Resources>
    <SolidColorBrush x:Key="Bg"     Color="#12141C"/>
    <SolidColorBrush x:Key="Side"   Color="#0D0F15"/>
    <SolidColorBrush x:Key="Card"   Color="#1A1D28"/>
    <SolidColorBrush x:Key="Line"   Color="#2A2E3D"/>
    <SolidColorBrush x:Key="Text"   Color="#ECEEF6"/>
    <SolidColorBrush x:Key="Muted"  Color="#A3A9BD"/>
    <SolidColorBrush x:Key="Accent" Color="#5865F2"/>

    <Style x:Key="Ico" TargetType="TextBlock">
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/>
      <Setter Property="VerticalAlignment" Value="Center"/>
    </Style>
    <Style x:Key="H1" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="FontSize" Value="22"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style x:Key="H2" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="FontSize" Value="15"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
    </Style>
    <Style x:Key="Sub" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="FontSize" Value="13"/>
      <Setter Property="TextWrapping" Value="Wrap"/>
      <Setter Property="LineHeight" Value="19"/>
    </Style>
    <Style x:Key="FactName" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Muted}"/>
      <Setter Property="FontSize" Value="12.5"/>
    </Style>
    <Style x:Key="FactVal" TargetType="TextBlock">
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="FontSize" Value="14"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Margin" Value="0,3,0,0"/>
      <Setter Property="TextTrimming" Value="CharacterEllipsis"/>
    </Style>

    <Style x:Key="Focus"><Setter Property="Control.Template"><Setter.Value><ControlTemplate>
      <Rectangle Stroke="#AEB6FF" StrokeThickness="2" RadiusX="9" RadiusY="9" Margin="-2"/>
    </ControlTemplate></Setter.Value></Setter></Style>

    <Style x:Key="Btn" TargetType="Button">
      <Setter Property="Foreground" Value="#ECEEF6"/>
      <Setter Property="Background" Value="#2A2E3D"/>
      <Setter Property="FontWeight" Value="SemiBold"/>
      <Setter Property="Height" Value="40"/>
      <Setter Property="Padding" Value="18,0"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Grid>
            <Border x:Name="b" Background="{TemplateBinding Background}" CornerRadius="8"/>
            <Border x:Name="h" Background="#FFFFFF" Opacity="0" CornerRadius="8"/>
            <ContentPresenter x:Name="c" HorizontalAlignment="Center" VerticalAlignment="Center" Margin="{TemplateBinding Padding}"/>
          </Grid>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="h" Property="Opacity" Value="0.08"/></Trigger>
            <Trigger Property="IsPressed" Value="True"><Setter TargetName="h" Property="Opacity" Value="0.16"/></Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="b" Property="Opacity" Value="0.45"/><Setter TargetName="c" Property="Opacity" Value="0.5"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
    <Style x:Key="Primary" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="{StaticResource Accent}"/>
      <Setter Property="Foreground" Value="#FFFFFF"/>
    </Style>
    <Style x:Key="Danger" TargetType="Button" BasedOn="{StaticResource Btn}">
      <Setter Property="Background" Value="#3A1E24"/>
      <Setter Property="Foreground" Value="#FFA3A8"/>
    </Style>

    <Style x:Key="Nav" TargetType="RadioButton">
      <Setter Property="Foreground" Value="#A3A9BD"/>
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="Margin" Value="0,0,0,4"/>
      <Setter Property="GroupName" Value="nav"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="RadioButton">
          <Border x:Name="b" Background="Transparent" CornerRadius="8" Padding="12,10">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="{TemplateBinding Tag}" Style="{StaticResource Ico}" FontSize="15" Width="28" Foreground="{TemplateBinding Foreground}"/>
              <ContentPresenter VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#161923"/></Trigger>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="b" Property="Background" Value="#23273A"/>
              <Setter Property="Foreground" Value="#FFFFFF"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>

    <Style x:Key="Switch" TargetType="ToggleButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ToggleButton">
          <Border x:Name="card" Background="{StaticResource Card}" BorderBrush="{StaticResource Line}" BorderThickness="1" CornerRadius="10" Padding="16,12">
            <Grid>
              <ContentPresenter VerticalAlignment="Center" HorizontalAlignment="Left"/>
              <Border x:Name="track" Width="40" Height="22" CornerRadius="11" Background="#3A3F52" HorizontalAlignment="Right" VerticalAlignment="Center">
                <Ellipse x:Name="knob" Width="16" Height="16" Fill="#FFFFFF" HorizontalAlignment="Left" Margin="3,0,3,0"/>
              </Border>
            </Grid>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="card" Property="BorderBrush" Value="#454B63"/></Trigger>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="track" Property="Background" Value="#5865F2"/>
              <Setter TargetName="knob" Property="HorizontalAlignment" Value="Right"/>
            </Trigger>
            <Trigger Property="IsEnabled" Value="False"><Setter TargetName="card" Property="Opacity" Value="0.5"/></Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>

    <Style x:Key="Opt" TargetType="RadioButton">
      <Setter Property="Cursor" Value="Hand"/>
      <Setter Property="GroupName" Value="mode"/>
      <Setter Property="Foreground" Value="{StaticResource Text}"/>
      <Setter Property="FocusVisualStyle" Value="{StaticResource Focus}"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="RadioButton">
          <Border x:Name="b" Background="Transparent" CornerRadius="6" Padding="10,7">
            <StackPanel Orientation="Horizontal">
              <Grid Width="18" Height="18" Margin="0,0,12,0">
                <Ellipse x:Name="ring" Stroke="#6B728C" StrokeThickness="2"/>
                <Ellipse x:Name="dot" Width="8" Height="8" Fill="#FFFFFF" Visibility="Collapsed"/>
              </Grid>
              <ContentPresenter VerticalAlignment="Center"/>
            </StackPanel>
          </Border>
          <ControlTemplate.Triggers>
            <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#222635"/></Trigger>
            <Trigger Property="IsChecked" Value="True">
              <Setter TargetName="ring" Property="Stroke" Value="#5865F2"/><Setter TargetName="ring" Property="Fill" Value="#5865F2"/>
              <Setter TargetName="dot" Property="Visibility" Value="Visible"/>
            </Trigger>
          </ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>

    <Style x:Key="Chrome" TargetType="Button">
      <Setter Property="Foreground" Value="#A3A9BD"/>
      <Setter Property="Width" Value="40"/><Setter Property="Height" Value="32"/>
      <Setter Property="FontFamily" Value="Segoe MDL2 Assets"/><Setter Property="FontSize" Value="10"/>
      <Setter Property="Focusable" Value="False"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="Button">
          <Border x:Name="b" Background="Transparent" CornerRadius="6"><ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/></Border>
          <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="b" Property="Background" Value="#2A2E3D"/></Trigger></ControlTemplate.Triggers>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>

    <!-- ince kaydırma çubuğu -->
    <Style TargetType="ScrollBar">
      <Setter Property="Width" Value="10"/>
      <Setter Property="Template"><Setter.Value>
        <ControlTemplate TargetType="ScrollBar">
          <Track x:Name="PART_Track" IsDirectionReversed="True">
            <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb">
              <Border x:Name="t" Background="#3A3F52" CornerRadius="3" Margin="3,0,1,0"/>
              <ControlTemplate.Triggers><Trigger Property="IsMouseOver" Value="True"><Setter TargetName="t" Property="Background" Value="#5A6078"/></Trigger></ControlTemplate.Triggers>
            </ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track>
        </ControlTemplate>
      </Setter.Value></Setter>
    </Style>
  </Window.Resources>

  <Border x:Name="Root" Background="{StaticResource Bg}" CornerRadius="12" BorderBrush="{StaticResource Line}" BorderThickness="1" Margin="10">
    <Border.Effect><DropShadowEffect BlurRadius="18" ShadowDepth="0" Opacity="0.5"/></Border.Effect>
    <Grid>
      <Grid.ColumnDefinitions><ColumnDefinition Width="204"/><ColumnDefinition/></Grid.ColumnDefinitions>

      <!-- sol menü -->
      <Border Grid.Column="0" Background="{StaticResource Side}" CornerRadius="11,0,0,11">
        <Grid x:Name="DragSide" Background="Transparent" Margin="14,18,14,14">
          <StackPanel>
            <StackPanel Orientation="Horizontal" Margin="4,0,0,24">
              <Border Background="{StaticResource Accent}" CornerRadius="8" Width="32" Height="32" Margin="0,0,11,0">
                <TextBlock Text="B" Foreground="White" FontSize="19" FontWeight="Bold" HorizontalAlignment="Center" VerticalAlignment="Center"/>
              </Border>
              <TextBlock Text="BEYDPI" Foreground="White" FontSize="18" FontWeight="Bold" VerticalAlignment="Center"/>
            </StackPanel>
            <RadioButton x:Name="NavHome" Style="{StaticResource Nav}" Tag="&#xE80F;" Content="Durum" IsChecked="True"/>
            <RadioButton x:Name="NavTest" Style="{StaticResource Nav}" Tag="&#xE9D9;" Content="Bağlantı testi"/>
            <RadioButton x:Name="NavLog"  Style="{StaticResource Nav}" Tag="&#xE81C;" Content="Günlük"/>
            <RadioButton x:Name="NavSet"  Style="{StaticResource Nav}" Tag="&#xE713;" Content="Ayarlar"/>
            <RadioButton x:Name="NavHelp" Style="{StaticResource Nav}" Tag="&#xE897;" Content="Yardım"/>
          </StackPanel>
          <StackPanel VerticalAlignment="Bottom" Margin="6,0,0,0">
            <Button x:Name="UpdateBtn" Visibility="Collapsed" Style="{StaticResource Primary}" Height="34" FontSize="12.5" Padding="10,0" Margin="-4,0,0,10" Content="Yeni sürüm var"/>
            <TextBlock x:Name="VerText" Foreground="#8A90A6" FontSize="12"/>
          </StackPanel>
        </Grid>
      </Border>

      <Grid Grid.Column="1">
        <Grid x:Name="TitleBar" Background="Transparent" Height="46" VerticalAlignment="Top">
          <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,6,8,0" VerticalAlignment="Top">
            <Button x:Name="MinBtn" Style="{StaticResource Chrome}" Content="&#xE921;" ToolTip="Küçült"/>
            <Button x:Name="CloseBtn" Style="{StaticResource Chrome}" Content="&#xE8BB;" ToolTip="Kapat"/>
          </StackPanel>
        </Grid>

        <!-- DURUM -->
        <Grid x:Name="PageHome" Margin="28,46,28,24">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition/></Grid.RowDefinitions>
          <Border x:Name="StateCard" Background="{StaticResource Card}" CornerRadius="12" Padding="22,20">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition Width="Auto"/><ColumnDefinition/></Grid.ColumnDefinitions>
              <Border x:Name="StateBadge" Width="52" Height="52" CornerRadius="26" Background="#2A2E3D" VerticalAlignment="Top">
                <TextBlock x:Name="StateIcon" Text="&#xE895;" Style="{StaticResource Ico}" FontSize="22" Foreground="#FFFFFF" HorizontalAlignment="Center"/>
              </Border>
              <StackPanel Grid.Column="1" Margin="18,0,0,0" VerticalAlignment="Center">
                <TextBlock x:Name="StateText" Text="Durum okunuyor" Style="{StaticResource H1}"/>
                <TextBlock x:Name="StateSub" Text="Birkaç saniye sürer." Style="{StaticResource Sub}" Margin="0,4,0,0"/>
              </StackPanel>
            </Grid>
          </Border>

          <Border x:Name="ProblemBox" Grid.Row="1" Visibility="Collapsed" Background="#33212A" CornerRadius="10" Padding="16,12" Margin="0,12,0,0">
            <StackPanel Orientation="Horizontal">
              <TextBlock Text="&#xE7BA;" Style="{StaticResource Ico}" FontSize="16" Foreground="#FFA3A8" Margin="0,0,12,0"/>
              <TextBlock x:Name="ProblemText" Foreground="#FFD3D6" FontSize="13" TextWrapping="Wrap" MaxWidth="540" LineHeight="19"/>
            </StackPanel>
          </Border>

          <Grid Grid.Row="2" Margin="0,16,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="12"/><ColumnDefinition/></Grid.ColumnDefinitions>
            <ToggleButton x:Name="CbDiscord" Style="{StaticResource Switch}" IsChecked="True" AutomationProperties.Name="Discord">
              <StackPanel><TextBlock Text="Discord" Style="{StaticResource H2}"/><TextBlock Text="Mesaj, resim, sesli sohbet" Style="{StaticResource FactName}" Margin="0,2,0,0"/></StackPanel>
            </ToggleButton>
            <ToggleButton x:Name="CbRoblox" Grid.Column="2" Style="{StaticResource Switch}" IsChecked="True" AutomationProperties.Name="Roblox">
              <StackPanel><TextBlock Text="Roblox" Style="{StaticResource H2}"/><TextBlock Text="Giriş, site, oyuna katılma" Style="{StaticResource FactName}" Margin="0,2,0,0"/></StackPanel>
            </ToggleButton>
          </Grid>

          <Grid Grid.Row="3" Margin="0,14,0,0">
            <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="12"/><ColumnDefinition Width="150"/></Grid.ColumnDefinitions>
            <Button x:Name="InstallBtn" Style="{StaticResource Primary}" Height="46" FontSize="15" Content="Kur"/>
            <Button x:Name="PowerBtn" Grid.Column="2" Style="{StaticResource Btn}" Height="46" Content="Başlat"/>
          </Grid>

          <Grid Grid.Row="4" Margin="0,18,0,0">
            <Grid x:Name="Facts" VerticalAlignment="Top">
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition/><ColumnDefinition/></Grid.ColumnDefinitions>
              <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
              <StackPanel Margin="2,0,10,0"><TextBlock Text="Yöntem" Style="{StaticResource FactName}"/><TextBlock x:Name="ModeVal" Text="-" Style="{StaticResource FactVal}"/></StackPanel>
              <StackPanel Grid.Column="1" Margin="2,0,10,0"><TextBlock Text="DNS" Style="{StaticResource FactName}"/><TextBlock x:Name="DnsVal" Text="-" Style="{StaticResource FactVal}"/></StackPanel>
              <StackPanel Grid.Column="2" Margin="2,0,0,0"><TextBlock Text="Bilgisayar açılınca" Style="{StaticResource FactName}"/><TextBlock x:Name="TaskVal" Text="-" Style="{StaticResource FactVal}"/></StackPanel>
              <StackPanel Grid.Row="1" Grid.ColumnSpan="3" Margin="2,18,0,0"><TextBlock Text="Son olay" Style="{StaticResource FactName}"/><TextBlock x:Name="LastVal" Text="-" Style="{StaticResource FactVal}" FontWeight="Normal"/></StackPanel>
            </Grid>
            <Border x:Name="WorkBox" Visibility="Collapsed" Background="{StaticResource Side}" CornerRadius="10" Padding="16,12,8,12">
              <ScrollViewer x:Name="WorkScroll" VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel x:Name="WorkList" Margin="0,0,8,0"/></ScrollViewer>
            </Border>
          </Grid>
        </Grid>

        <!-- BAĞLANTI TESTİ -->
        <Grid x:Name="PageTest" Margin="28,46,28,24" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <Grid Margin="0,0,0,16">
            <StackPanel MaxWidth="440" HorizontalAlignment="Left">
              <TextBlock Text="Bağlantı testi" Style="{StaticResource H1}"/>
              <TextBlock Style="{StaticResource Sub}" Margin="0,4,0,0" Text="DNS sunucularını ve tüm yöntemleri hattında dener, en uygun olanı seçip kaydeder. 10-15 saniye sürer."/>
            </StackPanel>
            <Button x:Name="TestBtn" Style="{StaticResource Primary}" HorizontalAlignment="Right" VerticalAlignment="Bottom" Content="Testi başlat"/>
          </Grid>
          <Border Grid.Row="1" Background="{StaticResource Side}" CornerRadius="10" Padding="18,14,8,14">
            <ScrollViewer x:Name="TestScroll" VerticalScrollBarVisibility="Auto" Focusable="False">
              <StackPanel x:Name="TestList" Margin="0,0,10,0">
                <TextBlock Style="{StaticResource Sub}" Text="Discord veya Roblox açılmıyorsa, yavaşsa ya da operatör değiştirdiysen testi başlat."/>
              </StackPanel>
            </ScrollViewer>
          </Border>
          <StackPanel Grid.Row="2" Margin="0,14,0,0">
            <StackPanel Orientation="Horizontal">
              <Button x:Name="CopyBtn"  Style="{StaticResource Btn}" IsEnabled="False" Content="Raporu kopyala"/>
              <Button x:Name="IssueBtn" Style="{StaticResource Btn}" IsEnabled="False" Margin="10,0,0,0" Content="Sorunu bize bildir"/>
              <Button x:Name="DiscordLogBtn" Style="{StaticResource Btn}" Margin="10,0,0,0" Content="Discord tanısı"/>
            </StackPanel>
            <TextBlock x:Name="TestHint" Style="{StaticResource FactName}" Margin="0,6,0,0" Text="Discord takıldıysa son 5 dakikayı Discord tanısı ile incele."/>
          </StackPanel>
        </Grid>

        <!-- GÜNLÜK -->
        <Grid x:Name="PageLog" Margin="28,46,28,24" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <StackPanel Margin="0,0,0,16">
            <TextBlock Text="Günlük" Style="{StaticResource H1}"/>
            <TextBlock x:Name="LogSum" Style="{StaticResource Sub}" Margin="0,4,0,0" Text=" "/>
          </StackPanel>
          <Border Grid.Row="1" Background="{StaticResource Side}" CornerRadius="10" Padding="18,14,8,14">
            <ScrollViewer x:Name="LogScroll" VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel x:Name="LogList" Margin="0,0,10,0"/></ScrollViewer>
          </Border>
          <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,14,0,0">
            <Button x:Name="LogFilterBtn" Style="{StaticResource Btn}" Content="Sadece sorunları göster"/>
            <Button x:Name="LogCopyBtn" Style="{StaticResource Btn}" Margin="10,0,0,0" Content="Kopyala"/>
          </StackPanel>
        </Grid>

        <!-- AYARLAR -->
        <Grid x:Name="PageSet" Margin="28,46,28,24" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <StackPanel Margin="0,0,0,14">
            <TextBlock Text="Ayarlar" Style="{StaticResource H1}"/>
            <TextBlock Style="{StaticResource Sub}" Margin="0,4,0,0" Text="Yöntemi Otomatik'te bırak. Elle seçim sadece sorun giderirken gerekir."/>
          </StackPanel>
          <Border Grid.Row="1" Background="{StaticResource Card}" CornerRadius="10" Padding="14,12" Margin="0,0,0,12">
            <Grid>
              <Grid.ColumnDefinitions><ColumnDefinition/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
              <StackPanel VerticalAlignment="Center">
                <TextBlock Text="Sistem DNS (Cloudflare 1.1.1.1)" FontWeight="SemiBold" FontSize="13.5" Foreground="#ECEEF6"/>
                <TextBlock x:Name="CfDnsSub" FontSize="12.5" Foreground="#A3A9BD" Margin="0,2,0,0" Text="Durum kontrol ediliyor..."/>
              </StackPanel>
              <Button x:Name="CfDnsBtn" Grid.Column="1" Style="{StaticResource Btn}" VerticalAlignment="Center" Content="Cloudflare'e geçir"/>
            </Grid>
          </Border>
          <Border Grid.Row="2" Background="{StaticResource Card}" CornerRadius="10" Padding="10,10,6,10">
            <ScrollViewer VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel x:Name="ModePanel" Margin="0,0,8,0"/></ScrollViewer>
          </Border>
          <Grid Grid.Row="3" Margin="0,14,0,0">
            <StackPanel Orientation="Horizontal">
              <Button x:Name="ApplyBtn" Style="{StaticResource Primary}" IsEnabled="False" Content="Yöntemi uygula"/>
              <Button x:Name="FolderBtn" Style="{StaticResource Btn}" Margin="10,0,0,0" Content="Klasörü aç"/>
            </StackPanel>
            <Button x:Name="UninstallBtn" Style="{StaticResource Danger}" HorizontalAlignment="Right" Content="BEYDPI'yi kaldır"/>
          </Grid>
        </Grid>

        <!-- YARDIM -->
        <Grid x:Name="PageHelp" Margin="28,46,28,24" Visibility="Collapsed">
          <Grid.RowDefinitions><RowDefinition Height="Auto"/><RowDefinition/><RowDefinition Height="Auto"/></Grid.RowDefinitions>
          <TextBlock Text="Yardım" Style="{StaticResource H1}" Margin="0,0,0,14"/>
          <ScrollViewer Grid.Row="1" VerticalScrollBarVisibility="Auto" Focusable="False"><StackPanel x:Name="HelpList" Margin="0,0,10,0"/></ScrollViewer>
          <StackPanel Grid.Row="2" Orientation="Horizontal" Margin="0,14,0,0">
            <Button x:Name="RepoBtn" Style="{StaticResource Btn}" Content="GitHub sayfası"/>
            <Button x:Name="AskBtn" Style="{StaticResource Btn}" Margin="10,0,0,0" Content="Soru sor / sorun bildir"/>
          </StackPanel>
        </Grid>
      </Grid>

      <!-- uyarı penceresi -->
      <Border x:Name="Dialog" Grid.ColumnSpan="2" Visibility="Collapsed" Background="#B30A0B10" CornerRadius="11">
        <Border Background="#1F2330" BorderBrush="#363B4E" BorderThickness="1" CornerRadius="12" Width="470" Padding="26,24" VerticalAlignment="Center" HorizontalAlignment="Center">
          <StackPanel>
            <TextBlock x:Name="DlgTitle" Style="{StaticResource H1}" FontSize="18" TextWrapping="Wrap"/>
            <ScrollViewer MaxHeight="285" VerticalScrollBarVisibility="Auto" Margin="0,10,0,22">
              <TextBlock x:Name="DlgText" Foreground="#C6CBDA" FontSize="13.5" LineHeight="20" TextWrapping="Wrap"/>
            </ScrollViewer>
            <StackPanel x:Name="DlgButtons" Orientation="Horizontal" HorizontalAlignment="Right"/>
          </StackPanel>
        </Border>
      </Border>
    </Grid>
  </Border>
</Window>
'@

$win = [Windows.Markup.XamlReader]::Load((New-Object System.Xml.XmlNodeReader $xaml))
$ui = @{}
$xaml.SelectNodes('//*[@*[local-name()="Name"]]') | ForEach-Object {
    $n = $_.Attributes | Where-Object { $_.LocalName -eq 'Name' -and $_.Prefix -eq 'x' } | Select-Object -First 1
    if ($n) { $ui[$n.Value] = $win.FindName($n.Value) }
}
$ui.VerText.Text = "Sürüm $Version"

$brushes = @{}
function Brush([string]$hex) {
    if (-not $brushes[$hex]) { $brushes[$hex] = New-Object Windows.Media.SolidColorBrush ([Windows.Media.ColorConverter]::ConvertFromString($hex)) }
    $brushes[$hex]
}
function Icon([int]$code) { [string][char]$code }

# ---------------- uyarı penceresi ----------------
# buttons: @(@{ T = 'Metin'; S = 'Primary|Btn|Danger'; A = { ... } }, ...)
function Show-Dialog([string]$title, [string]$text, $buttons) {
    if (-not $buttons) { $buttons = @(@{ T = 'Tamam'; S = 'Primary' }) }
    $ui.DlgTitle.Text = $title
    $ui.DlgText.Text = $text
    $ui.DlgButtons.Children.Clear()
    foreach ($b in $buttons) {
        $x = New-Object Windows.Controls.Button
        $x.Content = $b.T
        $x.Style = $win.FindResource($b.S)
        $x.Margin = '10,0,0,0'
        $x.Tag = $b.A
        $x.Add_Click({ param($s, $e) $ui.Dialog.Visibility = 'Collapsed'; if ($s.Tag) { & $s.Tag } })
        $null = $ui.DlgButtons.Children.Add($x)
    }
    $ui.Dialog.Visibility = 'Visible'
    $null = $ui.DlgButtons.Children[$ui.DlgButtons.Children.Count - 1].Focus()
}

# ---------------- satır gösterimi ----------------
# "[+] ad: değer" biçimindeki çıktıyı simge + metin + sağda değer olarak gösterir
$Kinds = @{
    '+' = @{ I = 0xE73E; C = '#57C785'; T = '#DDE1EC' }
    '!' = @{ I = 0xE7BA; C = '#FF8086'; T = '#FFC9CC' }
    'i' = @{ I = 0xE946; C = '#8A90A6'; T = '#B4BACB' }
}
function Add-Row($panel, $scroll, [string]$line, [string]$time, [switch]$Split) {
    $t = $line.Trim()
    if (-not $t) { return }
    if ($t.StartsWith('# ')) {
        $h = New-Object Windows.Controls.TextBlock
        $h.Text = $t.Substring(2); $h.Style = $win.FindResource('H2')
        $h.Margin = $(if ($panel.Children.Count) { '0,14,0,6' } else { '0,0,0,6' })
        $null = $panel.Children.Add($h)
    } else {
        $kind = 'i'
        if ($t -match '^\[([+!i])\]\s*(.*)$') { $kind = $Matches[1]; $t = $Matches[2] }
        $k = $Kinds[$kind]
        $g = New-Object Windows.Controls.DockPanel
        $g.Margin = '0,3,0,3'
        if ($time) {
            $c = New-Object Windows.Controls.TextBlock
            $c.Text = $time; $c.Width = 66; $c.FontSize = 12.5; $c.Foreground = Brush '#8A90A6'; $c.VerticalAlignment = 'Top'; $c.Margin = '0,1,0,0'
            $null = $g.Children.Add($c)
        }
        $ic = New-Object Windows.Controls.TextBlock
        $ic.Text = Icon $k.I; $ic.FontFamily = 'Segoe MDL2 Assets'; $ic.FontSize = 13; $ic.Width = 26; $ic.Foreground = Brush $k.C; $ic.VerticalAlignment = 'Top'; $ic.Margin = '0,3,0,0'
        $null = $g.Children.Add($ic)
        if ($Split -and $t -match '^(.{2,48}?): ([^:]{2,40})$') {
            $t = $Matches[1]
            $v = New-Object Windows.Controls.TextBlock
            $v.Text = $Matches[2]; $v.FontSize = 13; $v.Foreground = Brush $k.T
            [Windows.Controls.DockPanel]::SetDock($v, 'Right')
            $null = $g.Children.Add($v)
        }
        $m = New-Object Windows.Controls.TextBlock
        $m.Text = $t; $m.FontSize = 13; $m.TextWrapping = 'Wrap'; $m.Foreground = Brush $k.T; $m.LineHeight = 18
        $null = $g.Children.Add($m)
        $null = $panel.Children.Add($g)
    }
    if ($scroll) { $scroll.ScrollToEnd() }
}

# ---------------- arka planda beydpi.ps1 çalıştırma ----------------
# Arayüz donmasın diye: çıktı geçici dosyaya yazılır, zamanlayıcı okuyup ekrana ekler
$script:job = $null
$script:queue = $null
$timer = New-Object Windows.Threading.DispatcherTimer
$timer.Interval = [TimeSpan]::FromMilliseconds(120)

function Read-New($j) {
    try {
        $fs = [IO.File]::Open($j.Out, 'Open', 'Read', 'ReadWrite')
        try {
            if ($fs.Length -le $j.Pos) { return '' }
            $null = $fs.Seek($j.Pos, 'Begin')
            $buf = New-Object byte[] ($fs.Length - $j.Pos)
            $n = $fs.Read($buf, 0, $buf.Length)
            $j.Pos += $n
            $chars = New-Object char[] ($n + 4)
            $c = $j.Dec.GetChars($buf, 0, $n, $chars, 0)      # yarım kalan Türkçe harfler bozulmasın
            return (New-Object string ($chars, 0, $c)).TrimStart([char]0xFEFF)
        } finally { $fs.Close() }
    } catch { return '' }
}
function Emit-Line($j, [string]$l) {
    $j.All += "$l`n"
    if ($j.Panel) { Add-Row $j.Panel $j.Scroll $l -Split:$j.Split }
}

$timer.Add_Tick({
    $j = $script:job
    if (-not $j) { $timer.Stop(); return }
    $exited = $j.P.HasExited
    $j.Partial += (Read-New $j)
    $parts = @($j.Partial -split "`r?`n")
    $j.Partial = $parts[-1]
    for ($k = 0; $k -lt $parts.Count - 1; $k++) { Emit-Line $j $parts[$k] }
    if ($exited) {
        if ($j.Partial) { Emit-Line $j $j.Partial }
        $err = $(try { [IO.File]::ReadAllText($j.Err) } catch { '' })
        Remove-Item $j.Out, $j.Err -ErrorAction SilentlyContinue
        $timer.Stop()
        $script:job = $null
        if ($j.Panel) { Set-Busy $false }
        & $j.Done $j.P.ExitCode $j.All $err
        if (-not $script:job -and $script:queue) { $q = $script:queue; $script:queue = $null; & $q }
    }
})

function Start-Bey([string]$argLine, [scriptblock]$done, $panel, $scroll, [switch]$Split) {
    if ($script:job) {
        # sessiz durum okuması sürüyorsa kullanıcının işlemi sıraya girer
        if ($panel) { $a = $argLine; $d = $done; $pn = $panel; $sc = $scroll; $sp = [bool]$Split
            $script:queue = { Start-Bey $a $d $pn $sc -Split:$sp }.GetNewClosure(); Set-Busy $true }
        return
    }
    $out = [IO.Path]::GetTempFileName(); $err = [IO.Path]::GetTempFileName()
    $p = Start-Process powershell.exe -PassThru -NoNewWindow -RedirectStandardOutput $out -RedirectStandardError $err `
           -ArgumentList "-NoProfile -ExecutionPolicy Bypass -File `"$Main`" $argLine"
    $null = $p.Handle   # ExitCode okunabilsin diye
    if ($panel) { $panel.Children.Clear(); Set-Busy $true }
    $script:job = @{ P = $p; Out = $out; Err = $err; Pos = 0; Partial = ''; All = ''; Done = $done; Panel = $panel; Scroll = $scroll
                     Split = [bool]$Split; Dec = (New-Object Text.UTF8Encoding $false).GetDecoder() }
    $timer.Start()
}

$script:busy = $false
function Set-Busy([bool]$busy) {
    $script:busy = $busy
    foreach ($b in 'InstallBtn', 'PowerBtn', 'CbDiscord', 'CbRoblox', 'UninstallBtn', 'TestBtn', 'ModePanel', 'CfDnsBtn') { $ui[$b].IsEnabled = -not $busy }
    $win.Cursor = $(if ($busy) { [Windows.Input.Cursors]::AppStarting } else { $null })
    if ($busy) { $ui.ApplyBtn.IsEnabled = $false } else { Update-Buttons }
}

# ---------------- yöntem listesi ----------------
$Modes = @(
    @('auto',        'Otomatik (önerilen)', 'Hattına uyan yöntemi kendisi bulur, operatör değişince yeniden ayarlar'),
    @('splitsni',    'splitsni',    'En uyumlusu: Cloudflare ve Google Cloud ile çalışır (3 TCP parçası)'),
    @('split2',      'split2',      'İlk 2 baytı ayrı TCP parçasıyla gönderir (Zapret multisplit)'),
    @('tlsrec',      'tlsrec',      'Site adını iki TLS kaydına böler (Vodafone Net AS15924 ile uyumlu)'),
    @('tlsrecmid',   'tlsrecmid',   'Site adının ortasından iki TLS kaydına böler'),
    @('tlsrec2',     'tlsrec2',     'ClientHello başından (5. bayt) iki TLS kaydına böler'),
    @('oob2',        'oob2',        'Hızlı (ByeDPI -o1). Kaspersky ile uyumlu'),
    @('oob',         'oob',         'Alan adının başında tek parça OOB (ByeDPI -o1+s)'),
    @('oobmid',      'oobmid',      'Alan adının ortasında tek parça OOB'),
    @('oobdis',      'oobdis',      'Vodafone profili: OOB + 2 bayt ters sıralı parça (-o1+s -d3+s)'),
    @('disoob',      'disoob',      'Ters sırayla OOB (ByeDPI -q1, Vodafone için)'),
    @('disoobsni',   'disoobsni',   'Alan adında ters sırayla OOB (ByeDPI -q1+s, Vodafone için)'),
    @('splitdis',    'splitdis',    '1 bayt bölme + alan adında ters sıralama (-s1 -d2+s)'),
    @('oobtls',      'oobtls',      'İki TLS kaydı + OOB (--tlsrec 1+s --oob 1+s)'),
    @('disordersni', 'disordersni', 'Alan adının başını ters sırayla gönderir'),
    @('disordertls', 'disordertls', 'İki TLS kaydına bölüp ters sırayla gönderir'),
    @('disorder',    'disorder',    'Paketin ilk 2 baytını ters sırayla gönderir'),
    @('recfrag',     'recfrag',     'Site adını çok küçük parçalara böler'),
    @('multi',       'multi',       'Site adını çok sayıda TLS kaydına böler'),
    @('frag',        'frag',        'En yavaşı, son çare')
)
foreach ($m in $Modes) {
    $rb = New-Object Windows.Controls.RadioButton
    $rb.Style = $win.FindResource('Opt'); $rb.Tag = $m[0]; $rb.IsChecked = ($m[0] -eq 'auto')
    $sp = New-Object Windows.Controls.StackPanel; $sp.Orientation = 'Horizontal'
    $a = New-Object Windows.Controls.TextBlock; $a.Text = $m[1]; $a.FontWeight = 'SemiBold'; $a.FontSize = 13.5; $a.Foreground = Brush '#ECEEF6'
    if ($m[0] -ne 'auto') { $a.Width = 96 } else { $a.Margin = '0,0,12,0' }
    $b = New-Object Windows.Controls.TextBlock; $b.Text = $m[2]; $b.FontSize = 13; $b.Foreground = Brush '#A3A9BD'
    $null = $sp.Children.Add($a); $null = $sp.Children.Add($b)
    $rb.Content = $sp
    $rb.Add_Checked({ Update-Buttons })
    $null = $ui.ModePanel.Children.Add($rb)
}
function Get-Mode { [string]($ui.ModePanel.Children | Where-Object { $_.IsChecked } | Select-Object -First 1).Tag }

# ---------------- durum ----------------
$script:status = $null
$script:firstStatus = $true

function Get-Selected {
    $svc = @()
    if ($ui.CbDiscord.IsChecked) { $svc += 'Discord' }
    if ($ui.CbRoblox.IsChecked)  { $svc += 'Roblox' }
    return $svc
}
function Is-Installed { $s = $script:status; return [bool]($s -and $s.task -and ($s.hosts -or $s.dns)) }

function Update-Buttons {
    if ($script:busy) { return }
    $s = $script:status
    if (-not $s) { return }
    $inst = Is-Installed
    $changed = $inst -and ((@($s.services) -join ',') -ne (@(Get-Selected) -join ','))
    $ui.InstallBtn.Content = $(if (-not $inst) { 'Kur' } elseif ($changed) { 'Değişikliği uygula' } else { 'Onar' })
    # her şey yolundayken ana buton öne çıkmasın
    $ui.InstallBtn.Style = $win.FindResource($(if ($inst -and -not $changed -and $s.proxy) { 'Btn' } else { 'Primary' }))
    $ui.PowerBtn.Content = $(if ($s.proxy) { 'Durdur' } else { 'Başlat' })
    $ui.PowerBtn.IsEnabled = $inst -or $s.proxy
    $ui.UninstallBtn.IsEnabled = [bool]($s.task -or $s.hosts -or $s.dns -or $s.proxy)
    $ui.ApplyBtn.IsEnabled = $inst -and ((Get-Mode) -ne [string]$s.mode)
}

function Set-State([string]$color, [int]$icon, [string]$title, [string]$sub) {
    $ui.StateBadge.Background = Brush $color
    $ui.StateIcon.Text = Icon $icon
    $ui.StateText.Text = $title
    $ui.StateSub.Text = $sub
}

function Show-Status($s) {
    $script:status = $s
    $names = @($s.services) -join ' ve '
    if ((Is-Installed) -and $s.proxy) {
        Set-State '#2F8F57' 0xE73E 'Çalışıyor' "$names açık. Bu pencereyi kapatabilirsin, BEYDPI arka planda çalışmaya devam eder."
    } elseif (Is-Installed) {
        Set-State '#A86B12' 0xE769 'Durduruldu' "$names şu an bağlanamaz. Tekrar açmak için Başlat'a bas."
    } elseif ($s.hosts -or $s.task -or $s.dns) {
        Set-State '#A86B12' 0xE7BA 'Kurulum yarım kalmış' 'Tamamlamak için Kur''a bas.'
    } else {
        Set-State '#3A3F52' 0xE896 'Kurulu değil' 'Aşağıdan servisleri seç ve Kur''a bas. Bir kez kurman yeterli.'
    }
    $m = [string]$s.mode
    $ui.ModeVal.Text = $(if (-not $m) { '-' } elseif ($m -eq 'auto') { 'Otomatik' + $(if ($s.learned) { " ($($s.learned))" }) } else { "$m (elle seçildi)" })
    $ui.DnsVal.Text  = $(if ($s.sysdns) { 'Cloudflare 1.1.1.1 (sistem)' } elseif ($s.dns) { 'Yerel DNS kuralı' } elseif ($s.hosts) { 'Proxy içinde' } else { '-' })
    $ui.CfDnsSub.Text = $(if ($s.sysdns) { 'Açık: Cloudflare DNS (1.1.1.1)' } else { 'Kapalı: mevcut ağ ayarları kullanılıyor' })
    $ui.CfDnsBtn.Content = $(if ($s.sysdns) { "Otomatik DNS'e dön" } else { "Cloudflare'e geçir" })
    $ui.TaskVal.Text = $(if ($s.task) { 'Kendiliğinden başlar' } else { '-' })

    $c = @($s.conflicts)
    if ($c.Count) {
        $ui.ProblemText.Text = "$($c -join ', ') çalışıyor. BEYDPI ile aynı işi yaptığı için ikisi birlikte çalışamaz. Onar'a basarsan durdurmayı teklif ederim."
        $ui.ProblemBox.Visibility = 'Visible'
    } else { $ui.ProblemBox.Visibility = 'Collapsed' }

    if ($script:firstStatus) {
        $script:firstStatus = $false
        $svc = @($s.services)
        if ($svc.Count) { $ui.CbDiscord.IsChecked = $svc -contains 'Discord'; $ui.CbRoblox.IsChecked = $svc -contains 'Roblox' }
        if ($m) { foreach ($rb in $ui.ModePanel.Children) { if ($rb.Tag -eq $m) { $rb.IsChecked = $true } } }
    }
    Update-Last
    Update-Buttons
}

function Refresh-Status {
    Start-Bey '-Action statusjson' {
        param($code, $all, $err)
        try {
            $json = ($all -split "`n" | Where-Object { $_.Trim().StartsWith('{') } | Select-Object -Last 1)
            Show-Status ($json | ConvertFrom-Json)
        } catch {
            Set-State '#A8323A' 0xE7BA 'Durum okunamadı' 'PowerShell engelleniyor olabilir. BEYDPI klasörünü antivirüsün güvenilenler listesine ekleyip pencereyi yeniden aç.'
        }
    }
}

# ---------------- günlük ----------------
$script:logOnlyBad = $false
$script:logStamp = ''
function Read-Log {
    if (-not (Test-Path $LogFile)) { return @() }
    try {
        $fs = [IO.File]::Open($LogFile, 'Open', 'Read', 'ReadWrite')
        try {
            $max = 64KB
            if ($fs.Length -gt $max) { $null = $fs.Seek(-$max, 'End') }
            $txt = (New-Object IO.StreamReader ($fs, [Text.Encoding]::UTF8)).ReadToEnd()
        } finally { $fs.Close() }
        $res = New-Object System.Collections.ArrayList
        foreach ($l in ($txt -split "`r?`n")) {
            if ($l -match '^(\d\d:\d\d:\d\d) (\[[+!i]\] .+)$') { $null = $res.Add(@{ T = $Matches[1]; L = $Matches[2] }) }
        }
        return $res.ToArray()
    } catch { return @() }
}

function Get-DiscordDiagnostic([DateTimeOffset]$now) {
    $culture = [Globalization.CultureInfo]::InvariantCulture
    $since = $now.AddMinutes(-5)
    $phoenix = Join-Path $env:LOCALAPPDATA 'Discord\phoenix\logs'
    $legacy = Join-Path $env:APPDATA 'discord\logs'
    $paths = @(
        (Join-Path $phoenix 'discord-desktop.log')
        (Join-Path $phoenix 'discord-desktop.log.1')
        (Join-Path $phoenix 'process-1\discord-desktop.log')
        (Join-Path $legacy 'Discord_updater_rCURRENT.log')
    )
    $readable = $false
    $events = @(foreach ($path in $paths) {
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { continue }
        try { $lines = @(Get-Content -LiteralPath $path -Tail 400 -Encoding UTF8); $readable = $true }
        catch { continue }
        foreach ($line in $lines) {
            $time = [DateTimeOffset]::MinValue
            if ($line.StartsWith('{')) {
                try { $entry = ConvertFrom-Json -InputObject $line -ErrorAction Stop } catch { continue }
                if ($entry.target -notmatch 'updater') { continue }
                if (-not [DateTimeOffset]::TryParse([string]$entry.timestamp, $culture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$time)) { continue }
                $message = [string]$entry.message
                $isError = $entry.level -in 'WARN', 'ERROR'
            } elseif ($line -match '^\[(?<stamp>\d{4}-\d{2}-\d{2} \d{2}:\d{2}:\d{2}(?:\.\d+)?(?:\s+(?:Z|[+-]\d{2}:?\d{2}))?)\](?<body>.*)$') {
                if (-not [DateTimeOffset]::TryParse($Matches.stamp, $culture, [Globalization.DateTimeStyles]::AssumeLocal, [ref]$time)) { continue }
                $message = $Matches.body
                $isError = $message -match '\b(?:WARN|ERROR|failed)\b'
            } else { continue }
            if ($time -lt $since -or $time -gt $now) { continue }

            # Ham mesajlar, URL yolları ve JSON alanları rapora eklenmez.
            $detail = switch -Regex ($message) {
                '\b(?:10054|ConnectionReset|connection reset|forcibly closed)\b' { 'TCP bağlantısı sıfırlandı (ConnectionReset)'; break }
                '\bNoCurrentVersion\b' { 'Yerel sürüm kaydı bulunamadı (NoCurrentVersion)'; break }
                '\b(?:timed out|timeout error|deadline exceeded)\b' { 'Zaman aşımı'; break }
                '\b(?:certificate|UnknownIssuer|CertExpired)\b' { 'Sertifika ile ilgili olay'; break }
                '\b(?:HTTP[/ ](?:[0-9.]+\s+)?|status(?: code)?\s*[:=]?\s*)([45][0-9]{2})\b' { "HTTP $($Matches[1])"; break }
                '\b(?:TLS|handshake)\b' { 'TLS ile ilgili olay'; break }
                '\b(?:Requesting manifest|fetching manifest|checking for updates)\b' { 'Güncelleme kontrolü'; break }
                'scheduled check ended' { 'Zamanlanmış güncelleme kontrolü sona erdi'; break }
                default { if ($isError) { 'Güncelleyici hata veya uyarı kaydetti' } }
            }
            if ($detail) { [pscustomobject]@{ Time = $time; Text = "Discord · $detail" } }
        }
    })

    $proxyEvents = @(foreach ($entry in (Read-Log)) {
        if ($entry.L -notmatch '(?<![\w.-])(updates\.discord\.com|(?:stable|ptb|canary)\.dl2\.discordapp\.net)(?![\w.-])') { continue }
        $hostName = $Matches[1]
        $local = $now.ToLocalTime()
        $date = $local.Date + [TimeSpan]::ParseExact($entry.T, 'hh\:mm\:ss', $culture)
        if ($date -gt $local.DateTime) { $date = $date.AddDays(-1) }
        $time = [DateTimeOffset]::new($date, [TimeZoneInfo]::Local.GetUtcOffset($date))
        if ($time -lt $since -or $time -gt $now) { continue }
        $detail = switch -Regex ($entry.L) {
            'ConnectionReset|10054|zorla kapatıldı' { 'TCP bağlantısı sıfırlandı'; break }
            'TLS denemesi başarısız' { 'TLS denemesi başarısız'; break }
            'bağlantı sonrası kesildi' { 'Bağlantı sonrası kesildi'; break }
            'istemci bağlantısı kurulamadı|engeli aşılamadı' { 'İstemci bağlantısı kurulamadı'; break }
            'bağlandı' { 'Proxy bağlantısı kuruldu'; break }
            default { if ($entry.L.StartsWith('[!]')) { 'Bağlantı hatası' } }
        }
        if ($entry.L -match 'TLS ClientHello (\d+) bayt · DNS adres sayısı (\d+)') {
            $detail = "TLS ClientHello $($Matches[1]) bayt · DNS adres sayısı $($Matches[2])"
        } elseif ($detail -and $entry.L -match 'TLS denemesi başarısız \(([a-z0-9]+)\)') {
            $detail += " · $($Matches[1])"
            if ($entry.L -match '· (gönderim|sunucu yanıtı) ·') { $detail += " · $($Matches[1])" }
        } elseif ($entry.L -match 'istemci beklemeyi bıraktı · (\d+) ms') {
            $detail = "İstemci beklemeyi bıraktı · $($Matches[1]) ms"
        }
        if ($detail) { [pscustomobject]@{ Time = $time; Text = "BEYDPI · $hostName · $detail" } }
    })
    $rows = @($events + $proxyEvents | Sort-Object Time, Text -Unique | Select-Object -Last 30)
    $summary = @("BEYDPI $Version Discord tanısı", "Yerel saat · $($since.ToLocalTime().ToString('yyyy-MM-dd HH:mm:ss zzz')) – $($now.ToLocalTime().ToString('HH:mm:ss'))")
    if (-not $readable) { $summary += 'Discord günlüğü bulunamadı veya okunamadı.' }
    elseif (-not $events.Count) { $summary += 'Bu aralıkta Discord güncelleyici kaydı bulunamadı.' }
    if (-not $proxyEvents.Count) { $summary += 'Bu aralıkta Discord güncellemesiyle ilgili BEYDPI kaydı bulunamadı.' }
    $summary += @($rows | ForEach-Object { "$($_.Time.ToLocalTime().ToString('HH:mm:ss')) · $($_.Text)" })
    return $summary -join "`r`n"
}

function Update-Last {
    $l = @(Read-Log)
    if ($l.Count) { $x = $l[-1]; $ui.LastVal.Text = "$($x.T.Substring(0,5))  " + $x.L.Substring(4) } else { $ui.LastVal.Text = 'Henüz kayıt yok' }
}

function Update-Log([switch]$Force) {
    $fi = New-Object IO.FileInfo $LogFile
    $stamp = $(if ($fi.Exists) { "$($fi.Length)" } else { '' })
    if (-not $Force -and $stamp -eq $script:logStamp) { return }
    $script:logStamp = $stamp
    $all = @(Read-Log)
    $badCount = @($all | Where-Object { $_.L.StartsWith('[!]') }).Count
    $okCount  = @($all | Where-Object { $_.L -like '*bağlandı*' }).Count
    $ui.LogSum.Text = $(if (-not $all.Count) { 'Proxy çalıştıkça bağlantılar burada görünür.' }
                        elseif ($badCount) { "Son kayıtlarda $okCount bağlantı, $badCount sorun var. Sorunlar sürüyorsa Bağlantı testi'ni çalıştır." }
                        else { "Son $okCount bağlantının hepsi başarılı." })
    $show = $(if ($script:logOnlyBad) { @($all | Where-Object { -not $_.L.StartsWith('[+]') }) } else { $all })
    $atEnd = $ui.LogScroll.VerticalOffset -ge $ui.LogScroll.ScrollableHeight - 30
    $ui.LogList.Children.Clear()
    if (-not $show.Count) { Add-Row $ui.LogList $null $(if ($script:logOnlyBad) { '[+] Kayıtlarda sorun yok.' } else { '[i] Henüz kayıt yok.' }) '' }
    $from = [Math]::Max(0, $show.Count - 150)
    for ($i = $from; $i -lt $show.Count; $i++) { Add-Row $ui.LogList $null $show[$i].L $show[$i].T }
    if ($atEnd -or $Force) { $ui.LogScroll.ScrollToEnd() }
}

# ---------------- işlem sonuçları ----------------
function Show-Work([bool]$on) {
    $ui.WorkBox.Visibility = $(if ($on) { 'Visible' } else { 'Collapsed' })
    $ui.Facts.Visibility   = $(if ($on) { 'Collapsed' } else { 'Visible' })
}

$AfterAction = {
    param($code, $all, $err)
    $retry = @{ T = 'Tekrar dene'; S = 'Primary'; A = { Start-Install } }
    $close = @{ T = 'Kapat'; S = 'Btn' }
    switch ($code) {
        0 { }
        2 { Show-Dialog 'Antivirüsün hosts dosyasını koruyor' ("Windows'un hosts dosyası değiştirilemedi.`n`n1. Antivirüsünü (ör. Kaspersky) birkaç dakikalığına duraklat.`n2. İşlemi tekrar dene.`n3. Antivirüsü geri aç.`n`nBu sadece kurulum ve kaldırmada gerekir.") @($close) }
        3 { Show-Dialog 'Bu bilgisayarda çalışmaz' (($all -split "`n" | Where-Object { $_ -match '^\[!\]' }) -replace '^\[!\]\s*', '' -join "`n") }
        4 { $who = [regex]::Match($all, 'kullanıyor: (.+)').Groups[1].Value.Trim()
            Show-Dialog '443 portu dolu' "BEYDPI'nin kullandığı 443 portunu başka bir program kullanıyor:`n$who`n`nBu programı kapat, sonra tekrar dene." @($close, $retry) }
        7 { Show-Dialog 'Proxy başlamadı' "Antivirüsün PowerShell'i engelliyor olabilir.`n`nBEYDPI klasörünü antivirüsün güvenilenler (istisna) listesine ekle ve tekrar dene. Klasör:`n$Dir" @($close, $retry) }
        default {
            Add-Row $ui.WorkList $ui.WorkScroll "[!] İşlem tamamlanamadı (kod $code)."
            $first = ($err -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 2) -join ' '
            if ($first) { Add-Row $ui.WorkList $ui.WorkScroll "[i] $first" }
        }
    }
    Refresh-Status
}

$script:installFlag = '-NoPrompt'
function Start-Install {
    Go 'NavHome'
    Show-Work $true
    Start-Bey "-Action install -Services `"$((Get-Selected) -join ',')`" -Mode $(Get-Mode) $script:installFlag" $AfterAction $ui.WorkList $ui.WorkScroll
}
function Ask-Install {
    if (@(Get-Selected).Count -eq 0) { Show-Dialog 'Servis seçmedin' 'Discord veya Roblox''tan en az birini aç.'; return }
    $script:installFlag = '-NoPrompt'
    $c = @(); if ($script:status) { $c = @($script:status.conflicts) }
    if ($c.Count) {
        Show-Dialog 'Çakışan program çalışıyor' "$($c -join ', ') BEYDPI ile aynı işi yapıyor, ikisi birlikte çalışınca bağlantı bozulur.`n`nŞimdi durdurup otomatik başlamasını kapatayım mı? Kalıcı çözüm o programı kaldırmak." @(
            @{ T = 'Vazgeç'; S = 'Btn' },
            @{ T = 'Durdurmadan kur'; S = 'Btn'; A = { Start-Install } },
            @{ T = 'Durdur ve kur'; S = 'Primary'; A = { $script:installFlag = '-StopConflicts'; Start-Install } })
        return
    }
    Start-Install
}

# ---------------- sayfalar ----------------
$Pages = @{ NavHome = 'PageHome'; NavTest = 'PageTest'; NavLog = 'PageLog'; NavSet = 'PageSet'; NavHelp = 'PageHelp' }
function Show-Page([string]$nav) {
    foreach ($k in $Pages.Keys) { $ui[$Pages[$k]].Visibility = $(if ($k -eq $nav) { 'Visible' } else { 'Collapsed' }) }
    if ($nav -eq 'NavLog') { Update-Log -Force }
    if ($nav -eq 'NavHome') { if (-not $script:busy) { Show-Work $false }; Update-Last }
}
function Go([string]$nav) { if (-not $ui[$nav].IsChecked) { $ui[$nav].IsChecked = $true } }
foreach ($k in @($Pages.Keys)) { $ui[$k].Add_Checked({ param($s, $e) Show-Page $s.Name }) }

# ---------------- yardım ----------------
$Help = @(
    @('Discord "Checking for updates" ekranında kalıyor', 'Durum sayfası yeşil mi bak. Değilse Başlat''a bas. Yeşilse Bağlantı testi''ni çalıştır: hattına uyan yöntemi bulur ve kaydeder. Sonra Discord''u tamamen kapatıp aç.'),
    @('Vodafone kullanıyorum, bağlanmıyor', 'Yöntem Otomatik olsun ve Bağlantı testi''ni çalıştır. Yine olmazsa "Sorunu bize bildir" ile raporu gönder; hattında hangi yöntemin geçtiğini rapordan görüyoruz.'),
    @('Antivirüs uyarı veriyor veya kurulum yarım kalıyor', 'BEYDPI hosts dosyasına birkaç satır ekler, antivirüsler bu dosyayı korur. Kurulum sırasında antivirüsü birkaç dakika duraklat, sonra geri aç.'),
    @('GoodbyeDPI, zapret veya SplitWire kullanıyordum', 'İkisi aynı anda çalışamaz. Önce onu kaldır, sonra BEYDPI''de Onar''a bas.'),
    @('Roblox açılmıyor', 'Roblox''u görev yöneticisinden tamamen kapatıp yeniden aç. Durum sayfasında Roblox''un açık olduğundan emin ol.'),
    @('Tarayıcıdan giremiyorum', 'Tarayıcının ayarlarından "Güvenli DNS"i kapat ve tarayıcıyı yeniden başlat.'),
    @('BEYDPI klasörünü taşıdım', 'Yeni yerinden BEYDPI.bat''ı açıp Onar''a bas.')
)
foreach ($h in $Help) {
    $q = New-Object Windows.Controls.TextBlock; $q.Text = $h[0]; $q.Style = $win.FindResource('H2'); $q.FontSize = 14; $q.TextWrapping = 'Wrap'
    $a = New-Object Windows.Controls.TextBlock; $a.Text = $h[1]; $a.Style = $win.FindResource('Sub'); $a.Margin = '0,4,0,18'
    $null = $ui.HelpList.Children.Add($q); $null = $ui.HelpList.Children.Add($a)
}

# ---------------- butonlar ----------------
function Open-Url([string]$u) { Start-Process explorer.exe -ArgumentList "`"$u`"" }
function Copy-Text([string]$t) { for ($i = 0; $i -lt 5; $i++) { try { [Windows.Clipboard]::SetDataObject($t, $true); return $true } catch { Start-Sleep -Milliseconds 80 } }; return $false }

$ui.InstallBtn.Add_Click({ Ask-Install })
$ui.ApplyBtn.Add_Click({ Ask-Install })
$ui.CbDiscord.Add_Click({ Update-Buttons })
$ui.CbRoblox.Add_Click({ Update-Buttons })
$ui.PowerBtn.Add_Click({
    Show-Work $true
    Start-Bey $(if ($script:status.proxy) { '-Action stop' } else { '-Action start' }) $AfterAction $ui.WorkList $ui.WorkScroll
})
$ui.UninstallBtn.Add_Click({
    Show-Dialog 'BEYDPI kaldırılsın mı?' 'Proxy, otomatik başlatma, DNS kuralı ve hosts kayıtları silinir. Discord ve Roblox tekrar engellenir.' @(
        @{ T = 'Vazgeç'; S = 'Btn' },
        @{ T = 'Kaldır'; S = 'Danger'; A = { Go 'NavHome'; Show-Work $true; Start-Bey '-Action uninstall' $AfterAction $ui.WorkList $ui.WorkScroll } })
})

$ui.TestBtn.Add_Click({
    $ui.CopyBtn.IsEnabled = $false; $ui.IssueBtn.IsEnabled = $false
    $ui.TestBtn.Content = 'Deneniyor...'
    Start-Bey '-Action test' {
        param($code, $all, $err)
        $ui.TestBtn.Content = 'Yeniden dene'
        if (-not $all.Trim()) { Add-Row $ui.TestList $ui.TestScroll ('[!] Test çalışmadı: ' + (($err -split "`r?`n" | Select-Object -First 2) -join ' ')) }
        $av = ''
        try { $av = @(Get-CimInstance -Namespace root/SecurityCenter2 -ClassName AntiVirusProduct | ForEach-Object { $_.displayName } | Select-Object -Unique) -join ', ' } catch { }
        $os = [Environment]::OSVersion.Version
        $bad = @(Read-Log | Where-Object { $_.L.StartsWith('[!]') } | Select-Object -Last 10 | ForEach-Object { "$($_.T) $($_.L)" })
        $txt = "BEYDPI $Version bağlantı raporu`r`nTarih: $(Get-Date -Format 'yyyy-MM-dd HH:mm')`r`nWindows: $os`r`nAntivirüs: $av`r`nYöntem ayarı: $(if ($script:status.mode) { $script:status.mode } else { 'görev ayarı okunamadı' })`r`n`r`n" +
               ($all.Trim() -replace "`r?`n", "`r`n") + $(if ($bad.Count) { "`r`n`r`n# Son sorunlar`r`n" + ($bad -join "`r`n") } else { '' })
        $script:report = $txt
        try { [IO.File]::WriteAllText($Report, $txt, (New-Object Text.UTF8Encoding $true)) } catch { }
        $ui.CopyBtn.IsEnabled = $true; $ui.IssueBtn.IsEnabled = $true
        Refresh-Status
    } $ui.TestList $ui.TestScroll -Split
})
$ui.CopyBtn.Add_Click({ if (Copy-Text $script:report) { $ui.TestHint.Text = 'Rapor kopyalandı.' } })
$ui.DiscordLogBtn.Add_Click({
    $script:discordDiagnostic = Get-DiscordDiagnostic ([DateTimeOffset]::Now)
    Show-Dialog 'Discord tanısı' ("Özeti inceledikten sonra kopyalayıp bağlantı raporuyla paylaşabilirsin.`r`n`r`n" + $script:discordDiagnostic) @(
        @{ T = 'Kapat'; S = 'Btn' },
        @{ T = 'Özeti kopyala'; S = 'Primary'; A = {
            if (Copy-Text $script:discordDiagnostic) { $ui.TestHint.Text = 'Discord tanısı kopyalandı.' }
            else { Show-Dialog 'Kopyalanamadı' 'Discord tanısını tekrar açıp kopyalamayı dene.' }
        } })
})
$ui.IssueBtn.Add_Click({
    $null = Copy-Text $script:report
    Show-Dialog 'Rapor kopyalandı' "GitHub'da sorun bildirme sayfası açılacak. Rapor kutusuna Ctrl+V ile yapıştır ve gönder.`n`nGitHub hesabın yoksa ücretsiz açabilirsin." @(
        @{ T = 'Vazgeç'; S = 'Btn' }, @{ T = 'Sayfayı aç'; S = 'Primary'; A = { Open-Url "$Repo/issues/new?template=baglanti-sorunu.yml" } })
})
$ui.LogFilterBtn.Add_Click({
    $script:logOnlyBad = -not $script:logOnlyBad
    $ui.LogFilterBtn.Content = $(if ($script:logOnlyBad) { 'Tümünü göster' } else { 'Sadece sorunları göster' })
    Update-Log -Force
})
$ui.LogCopyBtn.Add_Click({
    if (Copy-Text ((@(Read-Log) | Select-Object -Last 150 | ForEach-Object { "$($_.T) $($_.L)" }) -join "`r`n")) { $ui.LogSum.Text = 'Son kayıtlar kopyalandı.' }
})
$ui.CfDnsBtn.Add_Click({
    $act = $(if ($script:status -and $script:status.sysdns) { 'resetdns' } else { 'cfdns' })
    Go 'NavHome'; Show-Work $true
    Start-Bey "-Action $act" $AfterAction $ui.WorkList $ui.WorkScroll
})
$ui.FolderBtn.Add_Click({ Start-Process explorer.exe -ArgumentList "`"$Dir`"" })
$ui.RepoBtn.Add_Click({ Open-Url $Repo })
$ui.AskBtn.Add_Click({ Open-Url "$Repo/issues/new/choose" })
$ui.UpdateBtn.Add_Click({ Open-Url "$Repo/releases/latest" })
$ui.CloseBtn.Add_Click({ $win.Close() })
$ui.MinBtn.Add_Click({ $win.WindowState = 'Minimized' })
foreach ($d in 'TitleBar', 'DragSide') { $ui[$d].Add_MouseLeftButtonDown({ try { $win.DragMove() } catch { } }) }
$win.Add_KeyDown({ param($s, $e) if ($e.Key -eq 'Escape' -and $ui.Dialog.Visibility -eq 'Visible') { $ui.Dialog.Visibility = 'Collapsed' } })
$win.Add_Closing({ param($s, $e)
    if ($script:busy) { $e.Cancel = $true; Show-Dialog 'İşlem sürüyor' 'Yarım kalmaması için bitmesini bekle. Birkaç saniye sürer.' }
})

# ---------------- canlı izleme + yeni sürüm kontrolü ----------------
$script:upd = $null
$live = New-Object Windows.Threading.DispatcherTimer
$live.Interval = [TimeSpan]::FromSeconds(2)
$live.Add_Tick({
    if ($script:upd -and $script:upd.H.IsCompleted) {
        try {
            $tag = [string]($script:upd.P.EndInvoke($script:upd.H) | Select-Object -First 1)
            if ($tag -and [version]($tag.TrimStart('v')) -gt [version]$Version) { $ui.UpdateBtn.Content = "Yeni sürüm: $tag"; $ui.UpdateBtn.Visibility = 'Visible' }
        } catch { }
        $script:upd.P.Dispose(); $script:upd = $null
    }
    if ($script:busy -or $win.WindowState -eq 'Minimized') { return }
    if ($ui.PageLog.Visibility -eq 'Visible') { Update-Log }
    if ($ui.PageHome.Visibility -eq 'Visible') { Update-Last }
})

$win.Add_ContentRendered({
    Refresh-Status
    $live.Start()
    if (-not $env:BEYDPI_SNAPSHOT) {
        # GitHub'a sadece "son sürüm kaç?" sorulur, başka veri gönderilmez
        $ps = [powershell]::Create().AddScript({
            [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]0
            (Invoke-RestMethod 'https://api.github.com/repos/skeeyee404/BEYDPI/releases/latest' -TimeoutSec 6 -UserAgent 'BEYDPI').tag_name
        })
        $script:upd = @{ P = $ps; H = $ps.BeginInvoke() }
    }
})

# Geliştirici: BEYDPI_SNAPSHOT=dosya.png ise pencereyi resme çizip kapanır (README görselleri ve arayüz testi için)
# BEYDPI_SNAPSHOT_PAGE: NavHome, NavTest ...   BEYDPI_SNAPSHOT_CLICK: önce basılacak buton   BEYDPI_SNAPSHOT_WAIT: saniye
if ($env:BEYDPI_SNAPSHOT) {
    $script:snapStep = 0
    $snap = New-Object Windows.Threading.DispatcherTimer
    $snap.Interval = [TimeSpan]::FromSeconds(3)
    $snap.Add_Tick({
        $script:snapStep++
        if ($script:snapStep -eq 1) {
            if ($env:BEYDPI_SNAPSHOT_PAGE) { Go $env:BEYDPI_SNAPSHOT_PAGE }
            if ($env:BEYDPI_SNAPSHOT_CLICK) {
                $ui[$env:BEYDPI_SNAPSHOT_CLICK].RaiseEvent((New-Object Windows.RoutedEventArgs ([Windows.Controls.Primitives.ButtonBase]::ClickEvent)))
            }
            $snap.Interval = [TimeSpan]::FromSeconds([double]$(if ($env:BEYDPI_SNAPSHOT_WAIT) { $env:BEYDPI_SNAPSHOT_WAIT } else { 1 }))
            return
        }
        $snap.Stop()
        $win.UpdateLayout()
        $el = $win.Content
        $rtb = New-Object Windows.Media.Imaging.RenderTargetBitmap ([int]($win.ActualWidth * 2)), ([int]($win.ActualHeight * 2)), 192, 192, ([Windows.Media.PixelFormats]::Pbgra32)
        $rtb.Render($el)
        $enc = New-Object Windows.Media.Imaging.PngBitmapEncoder
        $enc.Frames.Add([Windows.Media.Imaging.BitmapFrame]::Create($rtb))
        $fs = [IO.File]::Create($env:BEYDPI_SNAPSHOT); $enc.Save($fs); $fs.Close()
        $script:busy = $false
        $win.Close()
    })
    $snap.Start()
}
$null = $win.ShowDialog()
