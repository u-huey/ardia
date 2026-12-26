using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Threading;

public static unsafe class Typer {
  const int Bands = 128;
  [StructLayout(LayoutKind.Sequential)] struct Key { public ushort Code, Scan; public uint Flags, Time; public IntPtr Extra; }
  [StructLayout(LayoutKind.Explicit, Size = 40)] struct Input { [FieldOffset(0)] public uint Type; [FieldOffset(8)] public Key Key; }
  [StructLayout(LayoutKind.Sequential)] struct Header { public int Size, Width, Height; public short Planes, Bits; public int Compression, Image, X, Y, Used, Important; }
  [DllImport("user32.dll")] static extern uint SendInput(uint count, Input[] inputs, int size);
  [DllImport("user32.dll")] static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint pid);
  [DllImport("user32.dll")] static extern bool SetForegroundWindow(IntPtr window);
  [DllImport("user32.dll")] static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] static extern int GetSystemMetrics(int which);
  [DllImport("user32.dll")] static extern IntPtr GetDC(IntPtr window);
  [DllImport("user32.dll")] static extern bool SetProcessDPIAware();
  [DllImport("gdi32.dll")] static extern IntPtr CreateCompatibleDC(IntPtr dc);
  [DllImport("gdi32.dll")] static extern IntPtr CreateDIBSection(IntPtr dc, ref Header header, uint usage, out IntPtr bits, IntPtr section, uint offset);
  [DllImport("gdi32.dll")] static extern IntPtr SelectObject(IntPtr dc, IntPtr what);
  [DllImport("gdi32.dll")] static extern bool BitBlt(IntPtr to, int x, int y, int w, int h, IntPtr from, int fx, int fy, uint how);
  [DllImport("winmm.dll")] static extern uint timeBeginPeriod(uint ms);

  static readonly double Zero = (DateTime.UtcNow - DateTime.UnixEpoch).TotalMilliseconds;
  static readonly Stopwatch Clock = Stopwatch.StartNew();
  static double Now() => Zero + Clock.Elapsed.TotalMilliseconds;
  static void Until(double at) { double left; while ((left = at - Now()) > 0) { if (left > 2) Thread.Sleep((int)(left - 1)); else Thread.SpinWait(50); } }
  static string N(double value) => value.ToString("0.0", System.Globalization.CultureInfo.InvariantCulture);
  static volatile bool stop;
  static long looks;

  static void Watch(string path) {
    int w = GetSystemMetrics(0), h = GetSystemMetrics(1), stride = w * 4;
    IntPtr screen = GetDC(IntPtr.Zero), memory = CreateCompatibleDC(screen), bits;
    var header = new Header { Size = 40, Width = w, Height = -h, Planes = 1, Bits = 32 };
    SelectObject(memory, CreateDIBSection(memory, ref header, 0, out bits, IntPtr.Zero, 0));
    var old = new byte[stride * h];
    using var file = new StreamWriter(path);
    while (!stop) {
      double at = Now();
      BitBlt(memory, 0, 0, w, h, screen, 0, 0, 0x00CC0020);
      looks++;
      var line = new StringBuilder();
      var now = new ReadOnlySpan<byte>((void*)bits, stride * h);
      for (int band = 0; band < Bands; band++) {
        int count = 0, left = w, right = -1;
        for (int y = band * h / Bands; y < (band + 1) * h / Bands; y++) {
          var a = now.Slice(y * stride, stride);
          var b = new ReadOnlySpan<byte>(old, y * stride, stride);
          if (a.SequenceEqual(b)) continue;
          for (int x = 0; x < w; x++) {
            int i = x * 4;
            if (Math.Abs(a[i] - b[i]) > 24 || Math.Abs(a[i + 1] - b[i + 1]) > 24 || Math.Abs(a[i + 2] - b[i + 2]) > 24) { count++; if (x < left) left = x; if (x > right) right = x; }
          }
        }
        if (count > 0) line.Append(line.Length > 0 ? "," : "").Append($"[{band},{count},{left},{right}]");
      }
      if (line.Length > 0) file.WriteLine($"{{\"t\":{N(at)},\"b\":[{line}]}}");
      now.CopyTo(old);
      Until(at + 5);
    }
  }

  static void Press(ushort code, bool ctrl = false, bool shift = false) {
    var keys = new List<Input>();
    void Add(ushort key, bool up) => keys.Add(new Input { Type = 1, Key = new Key { Code = key, Flags = up ? 2u : 0u } });
    if (ctrl) Add(0x11, false);
    if (shift) Add(0x10, false);
    Add(code, false);
    Add(code, true);
    if (shift) Add(0x10, true);
    if (ctrl) Add(0x11, true);
    SendInput((uint)keys.Count, keys.ToArray(), sizeof(Input));
  }

  static string FrontApp() {
    GetWindowThreadProcessId(GetForegroundWindow(), out uint pid);
    try { return Process.GetProcessById((int)pid).MainModule.FileName; } catch { return ""; }
  }

  static bool BringForward(string folder) {
    for (int tries = 0; tries < 20; tries++) {
      if (FrontApp().StartsWith(folder, StringComparison.OrdinalIgnoreCase)) return true;
      foreach (var process in Process.GetProcesses()) {
        try {
          if (process.MainWindowHandle == IntPtr.Zero || !process.MainModule.FileName.StartsWith(folder, StringComparison.OrdinalIgnoreCase)) continue;
          Press(0x87);
          SetForegroundWindow(process.MainWindowHandle);
        } catch { }
      }
      Thread.Sleep(250);
    }
    return false;
  }

  public static void Run(string folder, string frames, int loops, double gap, double after) {
    SetProcessDPIAware();
    timeBeginPeriod(1);
    if (!BringForward(folder)) { Console.Error.WriteLine("not in front: " + FrontApp()); return; }
    SetCursorPos(GetSystemMetrics(0) - 200, GetSystemMetrics(1) - 140);
    var watcher = new Thread(() => Watch(frames));
    watcher.Start();
    Thread.Sleep(500);
    double began = Now();
    for (int k = 0; k < loops; k++) {
      if (!FrontApp().StartsWith(folder, StringComparison.OrdinalIgnoreCase)) { Console.Error.WriteLine("lost the front: " + FrontApp()); break; }
      var tail = new StringBuilder();
      for (int i = 0; i < 12; i++) tail.Append("wmkgxvqzh"[(i * 5 + k * 7) % 9]);
      string id = $"{(char)('a' + k % 8)}{100 + k}", text = $"127.0.0.1:8123/{id}/{tail}";
      double open = Now(), next = open + gap;
      var letters = new List<string>();
      Press((ushort)'T', ctrl: true);
      foreach (char c in text) {
        Until(next);
        double at = Now();
        Press(c == ':' ? (ushort)0xBA : c == '.' ? (ushort)0xBE : c == '/' ? (ushort)0xBF : (ushort)char.ToUpperInvariant(c), shift: c == ':');
        letters.Add(N(at));
        next = at + gap;
      }
      Until(next);
      double enter = Now();
      Press(0x0D);
      Console.WriteLine($"{{\"id\":\"{id}\",\"open\":{N(open)},\"letters\":[{string.Join(",", letters)}],\"enter\":{N(enter)}}}");
      Until(enter + after);
    }
    double ended = Now();
    long total = looks;
    stop = true;
    watcher.Join();
    Console.Error.WriteLine($"looks per second {total / ((ended - began) / 1000 + 0.5):0}, screen {GetSystemMetrics(0)}x{GetSystemMetrics(1)}");
  }
}
