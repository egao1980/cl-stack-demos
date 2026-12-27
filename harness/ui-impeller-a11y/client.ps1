#!/usr/bin/env pwsh
# The demo's client of UI Automation: a second process that reads one window and acts on it, as
# a screen reader does. src/client.lisp starts it; it is no command for a person.
#
# It runs only on a private desktop that cl-stack-accesskit/desktop made, and ends at once on
# any other: such a client can take the focus from the person at the machine. It starts from
# the window it is given, after a look at whose window that is, and never from the desktop's
# root. AutoSetFocus is off and read back. It has no command that sets the focus.
#
# Commands come on standard input, one a line, fields between tabs. Each is answered with one
# line, a Lisp form: (:ok VALUE) or (:error "WHAT").
$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::InputEncoding = $utf8
[Console]::OutputEncoding = $utf8
Add-Type -TypeDefinition @'
using System;
using System.Collections;
using System.Collections.Generic;
using System.Globalization;
using System.Runtime.InteropServices;
using System.Text;

// The interfaces of UIAutomationClient.h, each up to the last method used here. X.. only holds
// the place of a method that is not used.
[ComImport, Guid("34723AFF-0C9D-49D0-9896-7AB52DF8CD8A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IAutomation2 {
  void X00(); void X01(); void X02();
  IElement ElementFromHandle(IntPtr window);
  void X04(); void X05(); void X06(); void X07(); void X08(); void X09(); void X10(); void X11(); void X12();
  IWalker RawViewWalker();
  void X14(); void X15(); void X16(); void X17(); void X18(); void X19(); void X20(); void X21(); void X22(); void X23();
  void X24(); void X25(); void X26(); void X27(); void X28(); void X29(); void X30(); void X31(); void X32(); void X33();
  void X34(); void X35(); void X36(); void X37(); void X38(); void X39(); void X40(); void X41(); void X42(); void X43();
  void X44(); void X45(); void X46(); void X47(); void X48(); void X49(); void X50(); void X51(); void X52(); void X53(); void X54();
  int GetAutoSetFocus();
  void PutAutoSetFocus(int on);
}
[ComImport, Guid("D22108AA-8AC5-49A5-837B-37BBB3D7591E"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IElement {
  void X0(); void X1(); void X2(); void X3(); void X4(); void X5(); void X6();
  [return: MarshalAs(UnmanagedType.Struct)] object GetCurrentPropertyValue(int property);
  void X8(); void X9(); void X10(); void X11(); void X12();
  [return: MarshalAs(UnmanagedType.IUnknown)] object GetCurrentPattern(int pattern);
}
[ComImport, Guid("4042C624-389C-4AFC-A630-9DF854A541FC"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IWalker { void X0(); IElement FirstChild(IElement e); void X2(); IElement NextSibling(IElement e); }
[ComImport, Guid("FB377FBE-8EA6-46D5-9C73-6499642D3059"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IInvoke { void Invoke(); }
[ComImport, Guid("619BE086-1F4E-4EE4-BAFA-210128738730"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IExpandCollapse { void Expand(); void Collapse(); }
[ComImport, Guid("59213F4F-7346-49E5-B120-80555987A148"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IRangeValue { void SetValue(double value); }
[ComImport, Guid("A94CD8B1-0844-4CD6-9D2D-640537AB39E9"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IValue { void SetValue([MarshalAs(UnmanagedType.BStr)] string value); }
[ComImport, Guid("94CF8058-9B8D-4AB9-8BFD-4CD0A33C8C70"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IToggle { void Toggle(); }
[ComImport, Guid("A8EFA66A-0FDA-421A-9194-38021F3578EA"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface ISelectionItem { void Select(); }
[ComImport, Guid("32EBA289-3583-42C9-9C59-3B6D9A1E9B6A"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IText { void X0(); void X1(); IRanges GetSelection(); void X3(); IRange DocumentRange(); }
[ComImport, Guid("CE4AE76A-E717-4C98-81EA-47371D028EB6"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IRanges { int Length(); IRange Get(int index); }
[ComImport, Guid("A543CC6A-F4AE-494B-8239-C814481187A8"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
interface IRange {
  IRange Clone(); void X1(); void X2();
  void ExpandToEnclosingUnit(int unit);
  void X4(); void X5(); void X6(); void X7(); void X8();
  [return: MarshalAs(UnmanagedType.BStr)] string GetText(int max);
  void X10();
  int MoveEndpointByUnit(int endpoint, int unit, int count);
  void MoveEndpointByRange(int endpoint, IRange other, int otherEndpoint);
  void Select();
}

public static class DeskClient {
  [DllImport("user32.dll")] static extern uint GetWindowThreadProcessId(IntPtr window, out uint process);
  [DllImport("user32.dll")] static extern bool SetProcessDpiAwarenessContext(IntPtr context);
  [DllImport("user32.dll")] static extern IntPtr GetThreadDesktop(uint thread);
  [DllImport("kernel32.dll")] static extern uint GetCurrentThreadId();
  [DllImport("user32.dll", CharSet = CharSet.Unicode)]
  static extern bool GetUserObjectInformationW(IntPtr handle, int index, StringBuilder text, int size, out int needed);

  const int Invoke = 10000, Value = 10002, RangeValue = 10003, ExpandCollapse = 10005, SelectionItem = 10010, Text = 10014, Toggle = 10015;
  const int Start = 0, End = 1, Character = 0, Word = 2, Line = 3;
  static readonly string[] Kinds = ("Button Calendar CheckBox ComboBox Edit Hyperlink Image ListItem List Menu MenuBar MenuItem ProgressBar " +
    "RadioButton ScrollBar Slider Spinner StatusBar Tab TabItem Text ToolBar ToolTip Tree TreeItem Custom Group Thumb DataGrid DataItem " +
    "Document SplitButton Window Pane Header HeaderItem Table TitleBar Separator SemanticZoom AppBar").Split(' ');

  class Refusal : Exception { public Refusal(string text) : base(text) { } }
  class Keyword { public string Name; public override string ToString() => ":" + Name; }
  static Keyword Key(string name) => new Keyword { Name = name };

  static IAutomation2 automation;
  static IWalker walker;
  static IElement root, at;   // the window, and the element of the last "find"

  static string Desktop() {
    var name = new StringBuilder(256);
    return GetUserObjectInformationW(GetThreadDesktop(GetCurrentThreadId()), 2, name, 512, out _) ? name.ToString() : "";
  }

  static string Form(object value) {
    if (value == null) return "nil";
    if (value is Keyword) return value.ToString();
    if (value is bool b) return b ? "t" : "nil";
    if (value is string s) return "\"" + s.Replace("\\", "\\\\").Replace("\"", "\\\"") + "\"";
    if (value is IEnumerable list) { var parts = new List<string>(); foreach (var one in list) parts.Add(Form(one)); return "(" + string.Join(" ", parts) + ")"; }
    if (value is IFormattable f) return f.ToString("0.####", CultureInfo.InvariantCulture);
    return "\"" + value.GetType().Name + "\"";
  }

  static object Get(IElement e, int property) => e.GetCurrentPropertyValue(property);
  static string Kind(IElement e) { int kind = (int)Get(e, 30003) - 50000; return kind >= 0 && kind < Kinds.Length ? Kinds[kind] : "" + kind; }
  static string Name(IElement e) => Get(e, 30005) as string ?? "";
  static bool Has(IElement e, int pattern) => e.GetCurrentPattern(pattern) != null;
  static IEnumerable<IElement> Children(IElement e) { for (var c = walker.FirstChild(e); c != null; c = walker.NextSibling(c)) yield return c; }

  // What a screen reader would say of an element, and where it is on the screen in pixels.
  static List<object> Read(IElement e) {
    var states = new List<object>();
    if (!(bool)Get(e, 30010)) states.Add("disabled");
    if (Has(e, Toggle)) states.Add((int)Get(e, 30086) == 1 ? "on" : "off");
    if (Has(e, ExpandCollapse)) states.Add((int)Get(e, 30070) == 0 ? "collapsed" : "expanded");
    if (Has(e, SelectionItem) && (bool)Get(e, 30079)) states.Add("selected");
    if (Has(e, Value) && (bool)Get(e, 30046)) states.Add("read-only");
    if ((bool)Get(e, 30019)) states.Add("password");
    object value = Has(e, RangeValue) ? Get(e, 30047) : Has(e, Value) ? Get(e, 30045) : null;
    return new List<object> { Key("kind"), Kind(e), Key("name"), Name(e), Key("value"), value, Key("states"), states,
                              Key("text"), Has(e, Text), Key("place"), Get(e, 30001) };
  }
  static void Walk(IElement e, int depth, List<object> found) {
    var one = Read(e); one.Add(Key("depth")); one.Add(depth);
    found.Add(one);
    foreach (var child in Children(e)) Walk(child, depth + 1, found);
  }
  static IElement Find(IElement e, string kind, string name) {
    if (Kind(e) == kind && Name(e) == name) return e;
    foreach (var child in Children(e)) { var found = Find(child, kind, name); if (found != null) return found; }
    return null;
  }

  static void AddTexts(object value, List<object> texts) {
    if (value is string s) texts.Add(s);
    else if (value is IEnumerable list) foreach (var one in list) AddTexts(one, texts);
    else if (value is double || value is int) texts.Add(Form(value));
  }
  // Every text and number UI Automation has of an element and of what is below it.
  static void Everything(IElement e, List<object> texts) {
    for (int property = 30000; property < 30170; property++) {
      object value = null;
      try { value = Get(e, property); } catch (ArgumentException) { }
      AddTexts(value, texts);
    }
    if (e.GetCurrentPattern(Text) is IText text) texts.Add(text.DocumentRange().GetText(-1));
    foreach (var child in Children(e)) Everything(child, texts);
  }

  static T Pattern<T>(int pattern) where T : class => at.GetCurrentPattern(pattern) as T ?? throw new Refusal("the element does not offer that");
  static string Unit(IRange caret, int unit) { var range = caret.Clone(); range.ExpandToEnclosingUnit(unit); return range.GetText(-1); }

  static object Run(string[] f) {
    switch (f[0]) {
      case "attach": {
        var window = new IntPtr(long.Parse(f[1]));
        GetWindowThreadProcessId(window, out uint owner);
        if (owner == 0 || owner != uint.Parse(f[2])) throw new Refusal("not a window of the program");
        if (automation.GetAutoSetFocus() != 0) throw new Refusal("AutoSetFocus is on");
        root = at = automation.ElementFromHandle(window);
        return new List<object> { Key("desktop"), Desktop(), Key("auto-set-focus"), automation.GetAutoSetFocus() != 0 };
      }
      case "walk": { var found = new List<object>(); Walk(root, 0, found); return found; }
      case "find": { var found = Find(root, f[1], f[2]); if (found != null) at = found; return found != null; }
      case "read": return Read(at);
      case "everything": { var texts = new List<object>(); Everything(f[1] == "window" ? root : at, texts); return texts; }
      case "invoke": Pattern<IInvoke>(Invoke).Invoke(); return true;
      case "toggle": Pattern<IToggle>(Toggle).Toggle(); return true;
      case "expand": Pattern<IExpandCollapse>(ExpandCollapse).Expand(); return true;
      case "select": Pattern<ISelectionItem>(SelectionItem).Select(); return true;
      case "set-value": Pattern<IValue>(Value).SetValue(f[1]); return true;
      case "set-number": Pattern<IRangeValue>(RangeValue).SetValue(double.Parse(f[1], CultureInfo.InvariantCulture)); return true;
      case "text": return Pattern<IText>(Text).DocumentRange().GetText(-1);
      // caret N: put the caret before character N of the text.
      case "caret": {
        var range = Pattern<IText>(Text).DocumentRange();
        range.MoveEndpointByRange(End, range, Start);
        range.MoveEndpointByUnit(End, Character, int.Parse(f[1]));
        range.MoveEndpointByRange(Start, range, End);
        range.Select();
        return true;
      }
      // The character, the word and the line at the caret.
      case "units": {
        var caret = Pattern<IText>(Text).GetSelection().Get(0);
        return new List<object> { Unit(caret, Character), Unit(caret, Word), Unit(caret, Line) };
      }
      default: throw new Refusal("unknown command " + f[0]);
    }
  }

  static string What(Exception e) {
    if (e is Refusal) return e.Message;
    switch (unchecked((uint)e.HResult)) {
      case 0x80040200: return "ElementNotEnabled";
      case 0x80040201: return "ElementNotAvailable";
      case 0x80131509: return "InvalidOperation";
      default: return e.GetType().Name + " " + ((uint)e.HResult).ToString("X8");
    }
  }

  public static int Main() {
    if (!Desktop().StartsWith("cl-stack-accesskit-", StringComparison.Ordinal)) {
      Console.Error.WriteLine("refused: this client runs on a private desktop only, and this one is \"" + Desktop() + "\"");
      return 3;
    }
    SetProcessDpiAwarenessContext(new IntPtr(-4));   // places in the pixels of the screen
    automation = (IAutomation2)Activator.CreateInstance(Type.GetTypeFromCLSID(new Guid("E22AD333-B25F-460C-83D0-0581107395C9")));
    automation.PutAutoSetFocus(0);
    walker = automation.RawViewWalker();
    for (string line; (line = Console.In.ReadLine()) != null;) {
      string answer;
      try { answer = "(:ok " + Form(Run(line.Split('\t'))) + ")"; }
      catch (Exception e) { answer = "(:error " + Form(What(e)) + ")"; }
      // one line an answer: a line break in a text goes as U+2028
      Console.Out.WriteLine(answer.Replace("\r", "").Replace('\n', '\u2028'));
      Console.Out.Flush();
    }
    return 0;
  }
}
'@
exit [DeskClient]::Main()
