using System;
using System.Collections.Generic;
using System.Management.Automation;
using System.Runtime.InteropServices;
using System.Windows.Forms;

namespace PortableAudioSwitcher
{
    public static class NativeMethods
    {
        private const int DWMWA_WINDOW_CORNER_PREFERENCE = 33;
        private const int DWMWCP_ROUND = 2;

        [DllImport("user32.dll", SetLastError = true)]
        public static extern bool DestroyIcon(IntPtr hIcon);

        [DllImport("dwmapi.dll", PreserveSig = true)]
        private static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        public static void TryEnableRoundedCorners(IntPtr hwnd)
        {
            if (hwnd == IntPtr.Zero) return;

            try
            {
                int preference = DWMWCP_ROUND;
                DwmSetWindowAttribute(hwnd, DWMWA_WINDOW_CORNER_PREFERENCE, ref preference, sizeof(int));
            }
            catch (DllNotFoundException)
            {
            }
            catch (EntryPointNotFoundException)
            {
            }
        }
    }

    public sealed class NotificationForm : Form
    {
        private const int WS_EX_NOACTIVATE = 0x08000000;
        private const int WS_EX_TOOLWINDOW = 0x00000080;

        protected override bool ShowWithoutActivation
        {
            get { return true; }
        }

        protected override CreateParams CreateParams
        {
            get
            {
                CreateParams cp = base.CreateParams;
                cp.ExStyle |= WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW;
                return cp;
            }
        }

        protected override void OnHandleCreated(EventArgs e)
        {
            base.OnHandleCreated(e);
            NativeMethods.TryEnableRoundedCorners(Handle);
        }
    }

    public sealed class SwitchEventArgs : EventArgs
    {
        public string Message { get; private set; }
        public SwitchEventArgs(string message) { Message = message; }
    }

    public sealed class HotkeyWindow : NativeWindow, IDisposable
    {
        private const int WM_HOTKEY = 0x0312;
        private const uint MOD_NOREPEAT = 0x4000;
        private readonly int id;
        private readonly AudioDeviceKind deviceKind;
        private bool disposed;

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool RegisterHotKey(IntPtr hWnd, int id, uint fsModifiers, uint vk);

        [DllImport("user32.dll", SetLastError = true)]
        private static extern bool UnregisterHotKey(IntPtr hWnd, int id);

        public event EventHandler<SwitchEventArgs> Switched;

        public HotkeyWindow(int id, uint modifiers, uint key, AudioDeviceKind deviceKind)
        {
            this.id = id;
            this.deviceKind = deviceKind;
            CreateHandle(new CreateParams());

            if (!RegisterHotKey(Handle, id, modifiers | MOD_NOREPEAT, key))
            {
                int error = Marshal.GetLastWin32Error();
                DestroyHandle();
                throw new InvalidOperationException("Hotkey konnte nicht registriert werden. Windows-Fehlercode: " + error);
            }
        }

        protected override void WndProc(ref Message m)
        {
            if (m.Msg == WM_HOTKEY && m.WParam.ToInt32() == id)
            {
                string message;
                try
                {
                    if (deviceKind == AudioDeviceKind.InputMuteToggle)
                    {
                        message = AudioSwitcher.ToggleInputMute();
                    }
                    else if (deviceKind == AudioDeviceKind.Input)
                    {
                        message = AudioSwitcher.SwitchInputToNext(AudioSwitcherSettings.ExcludedInputDeviceNamePatterns);
                    }
                    else
                    {
                        message = AudioSwitcher.SwitchOutputToNext(AudioSwitcherSettings.ExcludedOutputDeviceNamePatterns);
                    }
                }
                catch (Exception ex)
                {
                    message = GetFailurePrefix() + ex.Message;
                }

                EventHandler<SwitchEventArgs> handler = Switched;
                if (handler != null) handler(this, new SwitchEventArgs(message));
            }

            base.WndProc(ref m);
        }

        public void Dispose()
        {
            if (disposed) return;
            disposed = true;
            UnregisterHotKey(Handle, id);
            DestroyHandle();
        }

        private string GetFailurePrefix()
        {
            if (deviceKind == AudioDeviceKind.InputMuteToggle)
            {
                return "Mikrofon-Stummschaltung fehlgeschlagen: ";
            }

            return deviceKind == AudioDeviceKind.Input
                ? "Mikrofon-Wechsel fehlgeschlagen: "
                : "Audioausgabe-Wechsel fehlgeschlagen: ";
        }
    }

    public static class AudioSwitcher
    {
        private const uint DEVICE_STATE_ACTIVE = 0x00000001;
        private const uint CLSCTX_ALL = 0x17;
        private static readonly PROPERTYKEY PKEY_Device_FriendlyName =
            new PROPERTYKEY(new Guid("a45c254e-df1c-4efd-8020-67d146a850e0"), 14);

        public static string SwitchOutputToNext(string[] excludedDeviceNamePatterns)
        {
            return SwitchToNext(
                EDataFlow.eRender,
                excludedDeviceNamePatterns,
                "Keine aktiven Ausgabegeraete gefunden.",
                "Keine aktiven Ausgabegeraete nach Anwendung der Ausschlussliste gefunden.",
                "Audioausgabe");
        }

        public static string SwitchInputToNext(string[] excludedDeviceNamePatterns)
        {
            return SwitchToNext(
                EDataFlow.eCapture,
                excludedDeviceNamePatterns,
                "Keine aktiven Mikrofone gefunden.",
                "Keine aktiven Mikrofone nach Anwendung der Ausschlussliste gefunden.",
                "Mikrofon");
        }

        public static string[] ListOutputDevices()
        {
            return ListActiveDeviceNames(EDataFlow.eRender);
        }

        public static string[] ListInputDevices()
        {
            return ListActiveDeviceNames(EDataFlow.eCapture);
        }

        public static AudioDeviceInfo[] GetOutputDevices(string[] excludedDeviceNamePatterns)
        {
            return GetActiveDevices(EDataFlow.eRender, excludedDeviceNamePatterns);
        }

        public static AudioDeviceInfo[] GetInputDevices(string[] excludedDeviceNamePatterns)
        {
            return GetActiveDevices(EDataFlow.eCapture, excludedDeviceNamePatterns);
        }

        public static string SelectOutputDevice(string deviceId)
        {
            return SelectDevice(EDataFlow.eRender, deviceId, "Audioausgabe");
        }

        public static string SelectInputDevice(string deviceId)
        {
            return SelectDevice(EDataFlow.eCapture, deviceId, "Mikrofon");
        }

        public static string ToggleInputMute()
        {
            IMMDeviceEnumerator enumerator = null;
            IMMDevice defaultDevice = null;
            object endpointVolumeObject = null;
            IAudioEndpointVolume endpointVolume = null;

            try
            {
                enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
                try
                {
                    enumerator.GetDefaultAudioEndpoint(EDataFlow.eCapture, ERole.eConsole, out defaultDevice);
                }
                catch (COMException)
                {
                    throw new InvalidOperationException("Kein aktives Standard-Mikrofon gefunden.");
                }

                if (defaultDevice == null)
                {
                    throw new InvalidOperationException("Kein aktives Standard-Mikrofon gefunden.");
                }

                string name = GetFriendlyName(defaultDevice);
                Guid endpointVolumeId = typeof(IAudioEndpointVolume).GUID;
                defaultDevice.Activate(ref endpointVolumeId, CLSCTX_ALL, IntPtr.Zero, out endpointVolumeObject);
                endpointVolume = (IAudioEndpointVolume)endpointVolumeObject;

                bool isMuted;
                ThrowIfFailed(endpointVolume.GetMute(out isMuted), "Mikrofon-Stummschaltung lesen");
                bool newMuteState = !isMuted;
                Guid eventContext = Guid.Empty;
                ThrowIfFailed(endpointVolume.SetMute(newMuteState, ref eventContext), "Mikrofon-Stummschaltung setzen");

                return newMuteState
                    ? "Mikrofon-Status: Stummgeschaltet (" + name + ")"
                    : "Mikrofon-Status: Aktiv (" + name + ")";
            }
            catch (COMException ex)
            {
                throw new InvalidOperationException(
                    "COM-Fehler beim Umschalten der Mikrofon-Stummschaltung: HRESULT 0x" + ex.ErrorCode.ToString("X8") + " \u2013 " + ex.Message, ex);
            }
            finally
            {
                ReleaseComObject(endpointVolume ?? endpointVolumeObject);
                ReleaseComObject(defaultDevice);
                ReleaseComObject(enumerator);
            }
        }

        private static string SwitchToNext(
            EDataFlow dataFlow,
            string[] excludedDeviceNamePatterns,
            string noDevicesMessage,
            string noDevicesAfterExclusionsMessage,
            string messagePrefix)
        {
            IMMDeviceEnumerator enumerator = null;
            IMMDeviceCollection collection = null;
            IMMDevice defaultDevice = null;

            try
            {
                enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
                enumerator.EnumAudioEndpoints(dataFlow, DEVICE_STATE_ACTIVE, out collection);

                uint count;
                collection.GetCount(out count);
                if (count == 0) throw new InvalidOperationException(noDevicesMessage);

                string defaultId = null;
                try
                {
                    enumerator.GetDefaultAudioEndpoint(dataFlow, ERole.eConsole, out defaultDevice);
                    if (defaultDevice != null)
                    {
                        defaultDevice.GetId(out defaultId);
                    }
                }
                catch (COMException)
                {
                    defaultId = null;
                }

                List<AudioDevice> devices = new List<AudioDevice>();

                for (uint i = 0; i < count; i++)
                {
                    IMMDevice device = null;
                    try
                    {
                        collection.Item(i, out device);
                        string id;
                        device.GetId(out id);
                        string name = GetFriendlyName(device);
                        if (!IsExcluded(name, excludedDeviceNamePatterns))
                        {
                            devices.Add(new AudioDevice(id, name));
                        }
                    }
                    finally
                    {
                        ReleaseComObject(device);
                    }
                }

                if (devices.Count == 0)
                {
                    throw new InvalidOperationException(noDevicesAfterExclusionsMessage);
                }

                devices.Sort(delegate (AudioDevice a, AudioDevice b)
                {
                    int nameCompare = StringComparer.OrdinalIgnoreCase.Compare(a.Name, b.Name);
                    return nameCompare != 0 ? nameCompare : StringComparer.OrdinalIgnoreCase.Compare(a.Id, b.Id);
                });

                int currentIndex = -1;
                if (defaultId != null)
                {
                    for (int i = 0; i < devices.Count; i++)
                    {
                        if (String.Equals(devices[i].Id, defaultId, StringComparison.OrdinalIgnoreCase))
                        {
                            currentIndex = i;
                            break;
                        }
                    }
                }

                int nextIndex = currentIndex < 0 ? 0 : (currentIndex + 1) % devices.Count;
                AudioDevice next = devices[nextIndex];

                ApplyDefaultEndpoint(enumerator, dataFlow, next.Id, next.Name);
                string statusSuffix = TryFormatEndpointStatus(enumerator, next.Id);

                return messagePrefix + ": " + next.Name + statusSuffix;
            }
            finally
            {
                ReleaseComObject(defaultDevice);
                ReleaseComObject(collection);
                ReleaseComObject(enumerator);
            }
        }

        private static string SelectDevice(EDataFlow dataFlow, string deviceId, string messagePrefix)
        {
            if (String.IsNullOrWhiteSpace(deviceId))
            {
                throw new InvalidOperationException("Keine gueltige Geraete-ID angegeben.");
            }

            IMMDeviceEnumerator enumerator = null;
            IMMDevice targetDevice = null;

            try
            {
                enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
                try
                {
                    enumerator.GetDevice(deviceId, out targetDevice);
                }
                catch (COMException)
                {
                    throw new InvalidOperationException("Das ausgewaehlte Audiogeraet ist nicht mehr verfuegbar.");
                }

                if (targetDevice == null)
                {
                    throw new InvalidOperationException("Das ausgewaehlte Audiogeraet ist nicht mehr verfuegbar.");
                }

                string name = GetFriendlyName(targetDevice);
                ApplyDefaultEndpoint(enumerator, dataFlow, deviceId, name);
                string statusSuffix = TryFormatEndpointStatus(enumerator, deviceId);

                return messagePrefix + ": " + name + statusSuffix;
            }
            finally
            {
                ReleaseComObject(targetDevice);
                ReleaseComObject(enumerator);
            }
        }

        private static void ApplyDefaultEndpoint(IMMDeviceEnumerator enumerator, EDataFlow dataFlow, string deviceId, string deviceName)
        {
            IPolicyConfig policyConfig = null;
            try
            {
                policyConfig = (IPolicyConfig)(new CPolicyConfigClient());
                ThrowIfFailed(policyConfig.SetDefaultEndpoint(deviceId, ERole.eConsole), "eConsole");
                ThrowIfFailed(policyConfig.SetDefaultEndpoint(deviceId, ERole.eMultimedia), "eMultimedia");
                if (AudioSwitcherSettings.SwitchCommunicationsRole)
                {
                    ThrowIfFailed(policyConfig.SetDefaultEndpoint(deviceId, ERole.eCommunications), "eCommunications");
                }
            }
            catch (COMException ex)
            {
                throw new InvalidOperationException(
                    "COM-Fehler beim Setzen des Standard-Audiogeraets '" + deviceName + "': HRESULT 0x" + ex.ErrorCode.ToString("X8") + " \u2013 " + ex.Message, ex);
            }
            finally
            {
                ReleaseComObject(policyConfig);
            }

            if (dataFlow == EDataFlow.eRender && AudioSwitcherSettings.UnmuteOnSwitch)
            {
                TryUnmuteEndpoint(enumerator, deviceId);
            }
        }

        private static AudioDeviceInfo[] GetActiveDevices(EDataFlow dataFlow, string[] excludedDeviceNamePatterns)
        {
            IMMDeviceEnumerator enumerator = null;
            IMMDeviceCollection collection = null;
            IMMDevice defaultDevice = null;
            List<AudioDeviceInfo> devices = new List<AudioDeviceInfo>();

            try
            {
                enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
                enumerator.EnumAudioEndpoints(dataFlow, DEVICE_STATE_ACTIVE, out collection);

                string defaultId = null;
                try
                {
                    enumerator.GetDefaultAudioEndpoint(dataFlow, ERole.eConsole, out defaultDevice);
                    if (defaultDevice != null)
                    {
                        defaultDevice.GetId(out defaultId);
                    }
                }
                catch (COMException)
                {
                    defaultId = null;
                }

                uint count;
                collection.GetCount(out count);

                for (uint i = 0; i < count; i++)
                {
                    IMMDevice device = null;
                    try
                    {
                        collection.Item(i, out device);
                        string id;
                        device.GetId(out id);
                        string name = GetFriendlyName(device);
                        if (!IsExcluded(name, excludedDeviceNamePatterns))
                        {
                            bool isDefault = defaultId != null && String.Equals(id, defaultId, StringComparison.OrdinalIgnoreCase);
                            devices.Add(new AudioDeviceInfo(id, name, isDefault));
                        }
                    }
                    finally
                    {
                        ReleaseComObject(device);
                    }
                }

                devices.Sort(delegate (AudioDeviceInfo a, AudioDeviceInfo b)
                {
                    int nameCompare = StringComparer.OrdinalIgnoreCase.Compare(a.Name, b.Name);
                    return nameCompare != 0 ? nameCompare : StringComparer.OrdinalIgnoreCase.Compare(a.Id, b.Id);
                });

                return devices.ToArray();
            }
            finally
            {
                ReleaseComObject(defaultDevice);
                ReleaseComObject(collection);
                ReleaseComObject(enumerator);
            }
        }

        private static string TryFormatEndpointStatus(IMMDeviceEnumerator enumerator, string deviceId)
        {
            IMMDevice device = null;
            object endpointVolumeObject = null;
            IAudioEndpointVolume endpointVolume = null;

            try
            {
                enumerator.GetDevice(deviceId, out device);

                Guid endpointVolumeId = typeof(IAudioEndpointVolume).GUID;
                device.Activate(ref endpointVolumeId, CLSCTX_ALL, IntPtr.Zero, out endpointVolumeObject);
                endpointVolume = (IAudioEndpointVolume)endpointVolumeObject;

                bool isMuted;
                if (endpointVolume.GetMute(out isMuted) >= 0 && isMuted)
                {
                    return " (Stumm)";
                }

                float scalarVolume;
                if (endpointVolume.GetMasterVolumeLevelScalar(out scalarVolume) >= 0)
                {
                    int percent = (int)Math.Round(scalarVolume * 100.0);
                    if (percent < 0) percent = 0;
                    if (percent > 100) percent = 100;
                    return " (" + percent + " %)";
                }
            }
            catch (COMException)
            {
            }
            catch (InvalidCastException)
            {
            }
            finally
            {
                ReleaseComObject(endpointVolume ?? endpointVolumeObject);
                ReleaseComObject(device);
            }

            return " (Pegel nicht verf\u00fcgbar)";
        }

        private static void TryUnmuteEndpoint(IMMDeviceEnumerator enumerator, string deviceId)
        {
            IMMDevice device = null;
            object endpointVolumeObject = null;
            IAudioEndpointVolume endpointVolume = null;

            try
            {
                enumerator.GetDevice(deviceId, out device);

                Guid endpointVolumeId = typeof(IAudioEndpointVolume).GUID;
                device.Activate(ref endpointVolumeId, CLSCTX_ALL, IntPtr.Zero, out endpointVolumeObject);
                endpointVolume = (IAudioEndpointVolume)endpointVolumeObject;

                bool isMuted;
                if (endpointVolume.GetMute(out isMuted) >= 0 && isMuted)
                {
                    Guid eventContext = Guid.Empty;
                    endpointVolume.SetMute(false, ref eventContext);
                }
            }
            catch (COMException)
            {
                // Best-effort: some virtual or special audio endpoints do not expose IAudioEndpointVolume.
            }
            catch (InvalidCastException)
            {
            }
            finally
            {
                ReleaseComObject(endpointVolume ?? endpointVolumeObject);
                ReleaseComObject(device);
            }
        }

        private static string[] ListActiveDeviceNames(EDataFlow dataFlow)
        {
            IMMDeviceEnumerator enumerator = null;
            IMMDeviceCollection collection = null;
            List<string> devices = new List<string>();

            try
            {
                enumerator = (IMMDeviceEnumerator)(new MMDeviceEnumerator());
                enumerator.EnumAudioEndpoints(dataFlow, DEVICE_STATE_ACTIVE, out collection);

                uint count;
                collection.GetCount(out count);

                for (uint i = 0; i < count; i++)
                {
                    IMMDevice device = null;
                    try
                    {
                        collection.Item(i, out device);
                        devices.Add(GetFriendlyName(device));
                    }
                    finally
                    {
                        ReleaseComObject(device);
                    }
                }

                devices.Sort(StringComparer.OrdinalIgnoreCase);
                return devices.ToArray();
            }
            finally
            {
                ReleaseComObject(collection);
                ReleaseComObject(enumerator);
            }
        }

        private static void ThrowIfFailed(int hresult, string role)
        {
            if (hresult < 0)
            {
                Exception error = Marshal.GetExceptionForHR(hresult);
                string detail = error == null ? "HRESULT 0x" + hresult.ToString("X8") : error.Message;
                throw new InvalidOperationException("Standard-Audiogeraet konnte fuer Rolle '" + role + "' nicht gesetzt werden: " + detail);
            }
        }

        private static bool IsExcluded(string deviceName, string[] excludedDeviceNamePatterns)
        {
            if (excludedDeviceNamePatterns == null || excludedDeviceNamePatterns.Length == 0) return false;

            foreach (string pattern in excludedDeviceNamePatterns)
            {
                if (String.IsNullOrWhiteSpace(pattern)) continue;

                var wp = new WildcardPattern(pattern.Trim(), WildcardOptions.IgnoreCase);
                if (wp.IsMatch(deviceName ?? String.Empty))
                {
                    return true;
                }
            }

            return false;
        }

        private static string GetFriendlyName(IMMDevice device)
        {
            IPropertyStore store = null;
            PROPVARIANT value = new PROPVARIANT();
            try
            {
                device.OpenPropertyStore(0, out store);
                PROPERTYKEY friendlyNameKey = PKEY_Device_FriendlyName;
                store.GetValue(ref friendlyNameKey, out value);
                string name = value.GetString();
                return String.IsNullOrWhiteSpace(name) ? "Unbenanntes Audiogeraet" : name;
            }
            finally
            {
                PropVariantClear(ref value);
                ReleaseComObject(store);
            }
        }

        private static void ReleaseComObject(object instance)
        {
            if (instance != null && Marshal.IsComObject(instance))
            {
                try
                {
                    // CoreAudio objects are native COM references. Releasing
                    // them explicitly avoids waiting for the .NET garbage
                    // collector to clean up Windows audio handles later.
                    Marshal.FinalReleaseComObject(instance);
                }
                catch (InvalidComObjectException)
                {
                }
            }
        }

        [DllImport("ole32.dll")]
        private static extern int PropVariantClear(ref PROPVARIANT pvar);
    }

    public sealed class AudioDeviceInfo
    {
        public string Id { get; private set; }
        public string Name { get; private set; }
        public bool IsDefault { get; private set; }

        public AudioDeviceInfo(string id, string name, bool isDefault)
        {
            Id = id;
            Name = name;
            IsDefault = isDefault;
        }
    }

    internal sealed class AudioDevice
    {
        public string Id { get; private set; }
        public string Name { get; private set; }
        public AudioDevice(string id, string name)
        {
            Id = id;
            Name = name;
        }
    }

    public static class AudioSwitcherSettings
    {
        public static string[] ExcludedOutputDeviceNamePatterns = new string[0];
        public static string[] ExcludedInputDeviceNamePatterns = new string[0];
        public static bool UnmuteOnSwitch = true;
        public static bool SwitchCommunicationsRole = true;
    }

    public enum AudioDeviceKind
    {
        Output = 0,
        Input = 1,
        InputMuteToggle = 2
    }

    internal enum EDataFlow
    {
        eRender = 0,
        eCapture = 1,
        eAll = 2
    }

    internal enum ERole
    {
        eConsole = 0,
        eMultimedia = 1,
        eCommunications = 2
    }

    // MMDeviceEnumerator is the documented CoreAudio COM object Windows uses
    // to list playback and recording devices.
    [ComImport]
    [Guid("bcde0395-e52f-467c-8e3d-c4579291692e")]
    internal class MMDeviceEnumerator { }

    // IMMDeviceEnumerator is the interface behind MMDeviceEnumerator. The GUID
    // tells .NET which native Windows interface layout to call.
    [ComImport]
    [Guid("a95664d2-9614-4f35-a746-de8db63617e6")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDeviceEnumerator
    {
        void EnumAudioEndpoints(EDataFlow dataFlow, uint dwStateMask, out IMMDeviceCollection ppDevices);
        void GetDefaultAudioEndpoint(EDataFlow dataFlow, ERole role, out IMMDevice ppEndpoint);
        void GetDevice([MarshalAs(UnmanagedType.LPWStr)] string pwstrId, out IMMDevice ppDevice);
        void RegisterEndpointNotificationCallback(IntPtr pClient);
        void UnregisterEndpointNotificationCallback(IntPtr pClient);
    }

    [ComImport]
    [Guid("0bd7a1be-7a1a-44db-8397-cc5392387b5e")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDeviceCollection
    {
        void GetCount(out uint pcDevices);
        void Item(uint nDevice, out IMMDevice ppDevice);
    }

    [ComImport]
    [Guid("d666063f-1587-4e43-81f1-b948e807363f")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IMMDevice
    {
        void Activate(ref Guid iid, uint dwClsCtx, IntPtr pActivationParams, [MarshalAs(UnmanagedType.IUnknown)] out object ppInterface);
        void OpenPropertyStore(uint stgmAccess, out IPropertyStore ppProperties);
        void GetId([MarshalAs(UnmanagedType.LPWStr)] out string ppstrId);
        void GetState(out uint pdwState);
    }

    [ComImport]
    [Guid("886d8eeb-8cf2-4446-8d02-cdba1dbdcf99")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IPropertyStore
    {
        void GetCount(out uint cProps);
        void GetAt(uint iProp, out PROPERTYKEY pkey);
        void GetValue(ref PROPERTYKEY key, out PROPVARIANT pv);
        void SetValue(ref PROPERTYKEY key, ref PROPVARIANT propvar);
        void Commit();
    }

    [ComImport]
    [Guid("5cdf2c82-841e-4546-9722-0cf74078229a")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IAudioEndpointVolume
    {
        [PreserveSig] int RegisterControlChangeNotify(IntPtr pNotify);
        [PreserveSig] int UnregisterControlChangeNotify(IntPtr pNotify);
        [PreserveSig] int GetChannelCount(out uint pnChannelCount);
        [PreserveSig] int SetMasterVolumeLevel(float fLevelDB, ref Guid pguidEventContext);
        [PreserveSig] int SetMasterVolumeLevelScalar(float fLevel, ref Guid pguidEventContext);
        [PreserveSig] int GetMasterVolumeLevel(out float pfLevelDB);
        [PreserveSig] int GetMasterVolumeLevelScalar(out float pfLevel);
        [PreserveSig] int SetChannelVolumeLevel(uint nChannel, float fLevelDB, ref Guid pguidEventContext);
        [PreserveSig] int SetChannelVolumeLevelScalar(uint nChannel, float fLevel, ref Guid pguidEventContext);
        [PreserveSig] int GetChannelVolumeLevel(uint nChannel, out float pfLevelDB);
        [PreserveSig] int GetChannelVolumeLevelScalar(uint nChannel, out float pfLevel);
        [PreserveSig] int SetMute([MarshalAs(UnmanagedType.Bool)] bool bMute, ref Guid pguidEventContext);
        [PreserveSig] int GetMute([MarshalAs(UnmanagedType.Bool)] out bool pbMute);
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct PROPERTYKEY
    {
        public Guid fmtid;
        public uint pid;

        public PROPERTYKEY(Guid fmtid, uint pid)
        {
            this.fmtid = fmtid;
            this.pid = pid;
        }
    }

    [StructLayout(LayoutKind.Sequential)]
    internal struct PROPVARIANT
    {
        public ushort vt;
        public ushort wReserved1;
        public ushort wReserved2;
        public ushort wReserved3;
        public IntPtr p;
        public IntPtr p2;

        public string GetString()
        {
            return vt == 31 && p != IntPtr.Zero ? Marshal.PtrToStringUni(p) : null;
        }
    }

    // IPolicyConfig is an undocumented Windows COM interface. It is stable on
    // Windows 10/11 today, but this block is the likely breaking point if a
    // future Windows release changes the internal CoreAudio policy API. It is
    // what lets this tool change the default audio device without admin rights.
    [ComImport]
    [Guid("870af99c-171d-4f9e-af0d-e63df40c2bc9")]
    internal class CPolicyConfigClient { }

    // This interface exposes Windows' internal audio-policy methods. The GUID
    // identifies the COM interface; method order matters for COM interop.
    [ComImport]
    [Guid("f8679f50-850a-41cf-9c72-430f290290c8")]
    [InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
    internal interface IPolicyConfig
    {
        [PreserveSig] int GetMixFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr ppFormat);
        [PreserveSig] int GetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, bool bDefault, IntPtr ppFormat);
        [PreserveSig] int ResetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName);
        [PreserveSig] int SetDeviceFormat([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr pEndpointFormat, IntPtr mixFormat);
        [PreserveSig] int GetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, bool bDefault, IntPtr pmftDefaultPeriod, IntPtr pmftMinimumPeriod);
        [PreserveSig] int SetProcessingPeriod([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr pmftPeriod);
        [PreserveSig] int GetShareMode([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr pMode);
        [PreserveSig] int SetShareMode([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, IntPtr mode);
        [PreserveSig] int GetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, ref PROPERTYKEY key, IntPtr pv);
        [PreserveSig] int SetPropertyValue([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, ref PROPERTYKEY key, ref PROPVARIANT pv);
        // Sets the default endpoint for one Windows audio role, for example
        // normal app audio, multimedia, or communication apps.
        [PreserveSig] int SetDefaultEndpoint([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, ERole role);
        [PreserveSig] int SetEndpointVisibility([MarshalAs(UnmanagedType.LPWStr)] string pszDeviceName, bool bVisible);
    }
}
