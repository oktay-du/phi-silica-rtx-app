using static PhiDesktop.UiText;
using System;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Drawing;
using System.Windows.Forms;
using System.Diagnostics;
using System.Text;
using System.Collections.Generic;
using System.Security.Cryptography;
using System.Threading.Tasks;
using System.Web.Script.Serialization;

[assembly:System.Reflection.AssemblyVersion("1.2.16.0")]
[assembly:System.Reflection.AssemblyProduct("Phi Silica RTX")]
namespace PhiDesktop {
static class DesktopPaths {
    // A new user profile can have a known LocalAppData path before the directory exists.
    // Resolve the location without falling back to the process working directory.
    public static string LocalData {
        get {
            var path=Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData,
                Environment.SpecialFolderOption.DoNotVerify);
            if(string.IsNullOrWhiteSpace(path) || !Path.IsPathRooted(path)
                || !string.Equals(Path.GetFullPath(path),path,StringComparison.OrdinalIgnoreCase))
                throw new InvalidOperationException("Windows could not resolve the local application data folder.");
            return path;
        }
    }
}

static class UiText {
    public static readonly string[] Codes={"en","de","tr","ar"};
    public static readonly string[] Names={"English","Deutsch","Türkçe","العربية"};
    static readonly string FileName=Path.Combine(DesktopPaths.LocalData,"App-Verbund","Phi","language.txt");
    static readonly Dictionary<string,string[]> Messages=new JavaScriptSerializer().Deserialize<Dictionary<string,string[]>>(Payload.Messages);
    public static int Current {get; private set;}
    static UiText(){
        try{Current=Math.Max(0,Array.IndexOf(Codes,File.ReadAllText(FileName).Trim()));}
        catch(Exception e) when(e is IOException || e is UnauthorizedAccessException){Current=0;}
    }
    public static string T(string english) {
        string[] options;
        return Current>0 && Messages.TryGetValue(english,out options)?options[Current-1]:english;
    }
    public static void SaveLanguage(int index){
        Directory.CreateDirectory(Path.GetDirectoryName(FileName));
        var temp=FileName+"."+Guid.NewGuid().ToString("N");
        try{
            File.WriteAllText(temp,Codes[index]);
            if(File.Exists(FileName))File.Replace(temp,FileName,null);else File.Move(temp,FileName);
            Current=index;
        }finally{if(File.Exists(temp))File.Delete(temp);}
    }
    static readonly Dictionary<string,string> Options=new Dictionary<string,string>{
        {"generate","Generate"},{"summarize","Summarize"},{"rewrite","Rewrite"},{"structured","Structured output"},
        {"table","Table"},{"embed","Embedding"},{"context","Context"},{"prompt-length","Prompt length"},
        {"stream","Stream"},{"speech","Transcribe"},{"cutout","Remove background"},{"scale","Enlarge image"},{"erase","Erase area"},
        {"en","English"},{"de","Deutsch"},{"tr","Türkçe"},{"fr","Français"},{"it","Italiano"},{"es","Español"}
    };
    public static string Choice(string id){
        string label;
        return T(Options.TryGetValue(id,out label)?label:id);
    }
}

static class Engine {
    public static readonly string[] Actions = { "Plan","Check","Verify","Ask","Text","OCR","Media","Setup","Open","Apps","RestoreSnapshot" };
    public static readonly string[] Models = {"PhiSilica","Phi3","Phi4","Aion","Media","PowerToys","AIDevGallery","FoundryLocal","Copilot","FoundryJS"};
    public static readonly string[] TextModes = {"generate","summarize","rewrite","structured","table","embed","context","prompt-length","stream"};
    public static readonly string[] Backends = {"Auto","Windows","Phi3","Phi4","NeuralSplice","Aion"};
    public static readonly string[] Media = {"speech","cutout","scale","erase"};
    public static readonly string[] Languages = {"de","en","tr","fr","it","es"};
    static string root;
    static readonly object gate=new object();
    static bool pythonReady, hostReady;
    static void Unpack(bool python=true, bool host=true) {
        lock(gate) {
            if((!python || pythonReady) && (!host || hostReady)) return;
            var parent=Path.Combine(DesktopPaths.LocalData,"App-Verbund","Phi");
            string path=root ?? Path.Combine(parent,Guid.NewGuid().ToString("N"));
            Directory.CreateDirectory(path);
            var created=new List<string>();
            try {
                using(var input=File.OpenRead(typeof(Engine).Assembly.Location))
                using(var mapped=System.IO.MemoryMappedFiles.MemoryMappedFile.CreateFromFile(input,null,0,System.IO.MemoryMappedFiles.MemoryMappedFileAccess.Read,HandleInheritability.None,true))
                using(var raw=mapped.CreateViewStream(input.Length-Payload.Length,Payload.Length,System.IO.MemoryMappedFiles.MemoryMappedFileAccess.Read)) {
                    using(var hash=SHA256.Create())
                        if(BitConverter.ToString(hash.ComputeHash(raw)).Replace("-","")!=Payload.Hash)
                            throw new InvalidDataException(T("Package verification failed."));
                    raw.Position=0;
                    using(var z=new ZipArchive(raw,ZipArchiveMode.Read)) {
                        foreach(var e in z.Entries) {
                            bool py=e.FullName.StartsWith("python/",StringComparison.Ordinal) || e.FullName.EndsWith(".py",StringComparison.Ordinal);
                            if(py ? (!python || pythonReady) : (!host || hostReady)) continue;
                            var file=Path.GetFullPath(Path.Combine(path,e.FullName));
                            if(!file.StartsWith(path+Path.DirectorySeparatorChar,StringComparison.OrdinalIgnoreCase))throw new InvalidDataException();
                            Directory.CreateDirectory(Path.GetDirectoryName(file));
                            using(var dest=new FileStream(file,FileMode.CreateNew,FileAccess.Write,FileShare.None)){
                                created.Add(file);
                                using(var source=e.Open())source.CopyTo(dest);
                            }
                        }
                    }
                }
                pythonReady|=python;hostReady|=host;root=path;
            } catch {
                foreach(var file in created) try { File.Delete(file); } catch(IOException){}
                if(root==null) try{Directory.Delete(path,true);}catch(IOException){}
                throw;
            }
        }
    }
    public static void Close() {
        if(root!=null) try { Directory.Delete(root,true); } catch(IOException){}catch(UnauthorizedAccessException){}
    }
    public static Dictionary<string,object> OnlineUpdate(object request) {
        Unpack(true,false);
        var json=new JavaScriptSerializer();
        var start=new ProcessStartInfo(Path.Combine(root,"python","python.exe"), "-P -B -X utf8 -m desktop_update");
        start.WorkingDirectory=root;
        start.UseShellExecute=false;
        start.CreateNoWindow=true;
        start.RedirectStandardOutput=true;
        // The embedded python314._pth confines imports. -I ignores PYTHON_JIT.
        foreach (var key in start.EnvironmentVariables.Keys.Cast<string>().Where(k => k.StartsWith("PYTHON", StringComparison.OrdinalIgnoreCase)).ToArray())
            start.EnvironmentVariables.Remove(key);
        start.EnvironmentVariables["PYTHON_JIT"]=Environment.GetEnvironmentVariable("PYTHON_JIT")=="0"?"0":"1";
        start.EnvironmentVariables["APP_CONTROL_DESKTOP_EXE"]=typeof(Engine).Assembly.Location;
        start.EnvironmentVariables["AV_GUI_REQUEST"]=json.Serialize(request);
        using(var process=Process.Start(start)){
            var text=process.StandardOutput.ReadToEnd();
            process.WaitForExit();
            if(process.ExitCode!=0)throw new IOException(T("Update check failed."));
            var result=json.Deserialize<Dictionary<string,object>>(text);
            if(result.ContainsKey("error"))throw new IOException((string)result["error"]);
            return result;
        }
    }
    public static int Cli(string[] args) {
        Unpack(true,args.Length!=1 || !new[]{"commands","capabilities","schema","mcp-config","--runtime-local"}.Contains(args[0]));
        var start=new ProcessStartInfo(Path.Combine(root,"python","python.exe"),
            "-P -B -u -X utf8 -m agent");
        start.WorkingDirectory=root;
        start.UseShellExecute=false;
        start.CreateNoWindow=true;
        start.RedirectStandardInput=start.RedirectStandardOutput=start.RedirectStandardError=true;
        // The embedded python314._pth confines imports. -I ignores PYTHON_JIT.
        foreach (var key in start.EnvironmentVariables.Keys.Cast<string>().Where(k => k.StartsWith("PYTHON", StringComparison.OrdinalIgnoreCase)).ToArray())
            start.EnvironmentVariables.Remove(key);
        start.EnvironmentVariables["PYTHON_JIT"]=Environment.GetEnvironmentVariable("PYTHON_JIT")=="0"?"0":"1";
        start.EnvironmentVariables["APP_CONTROL_DESKTOP_EXE"]=typeof(Engine).Assembly.Location;
        start.EnvironmentVariables["APP_CONTROL_PHI_ARGS"]=new JavaScriptSerializer().Serialize(args);
        start.EnvironmentVariables["DOTNET_ROOT"]=Path.Combine(root,"dotnet");
        start.EnvironmentVariables["PATH"]=Path.Combine(root,"dotnet")+";"+Path.Combine(root,"pwsh")+";"+start.EnvironmentVariables["PATH"];
        start.EnvironmentVariables["POWERSHELL_TELEMETRY_OPTOUT"]="1";
        start.EnvironmentVariables["POWERSHELL_UPDATECHECK"]="Off";
        using(var p=Process.Start(start)){
            Task stdout=p.StandardOutput.BaseStream.CopyToAsync(Console.OpenStandardOutput());
            Task stderr=p.StandardError.BaseStream.CopyToAsync(Console.OpenStandardError());
            if(args.Length==1 && (args[0]=="mcp"||args[0]=="json")){
                Task.Run(async ()=>{try{await Console.OpenStandardInput().CopyToAsync(p.StandardInput.BaseStream);p.StandardInput.Close();}catch(IOException){}});
            } else p.StandardInput.Close();
            p.WaitForExit();Task.WaitAll(stdout,stderr);return p.ExitCode;
        }
    }
    public static int Execute(Dictionary<string,object> args, Action<string> log, Func<bool> cancel=null) {
        if(!Actions.Contains((string)args["Action"])) throw new ArgumentException(T("Unknown function."));
        Unpack(false,true);
        var enc=new UTF8Encoding(false);
        var start=new ProcessStartInfo(Path.Combine(root,"dotnet","dotnet.exe"),
            "exec --runtimeconfig host.runtimeconfig.json pwsh/pwsh.dll -NoProfile -NoLogo -NonInteractive -STA -File Host.ps1");
        start.WorkingDirectory=root;
        start.UseShellExecute=false;
        start.CreateNoWindow=true;
        start.RedirectStandardInput=start.RedirectStandardOutput=start.RedirectStandardError=true;
        start.StandardOutputEncoding=start.StandardErrorEncoding=enc;
        start.EnvironmentVariables["DOTNET_ROOT"]=Path.Combine(root,"dotnet");
        start.EnvironmentVariables["PATH"]=Path.Combine(root,"dotnet")+";"+Path.Combine(root,"pwsh")+";"+start.EnvironmentVariables["PATH"];
        start.EnvironmentVariables["POWERSHELL_TELEMETRY_OPTOUT"]="1";
        start.EnvironmentVariables["POWERSHELL_UPDATECHECK"]="Off";
        using(var proc=new Process{StartInfo=start}){
            DataReceivedEventHandler output=(sender,e)=>{if(e.Data!=null)log(e.Data);};
            proc.OutputDataReceived+=output; proc.ErrorDataReceived+=output;
            proc.Start();
            proc.BeginOutputReadLine(); proc.BeginErrorReadLine();
            byte[] bytes=enc.GetBytes(new JavaScriptSerializer().Serialize(args));
            proc.StandardInput.BaseStream.Write(bytes,0,bytes.Length);
            proc.StandardInput.Close();
            while(!proc.WaitForExit(200)){
                if(cancel!=null && cancel() && !proc.HasExited){
                    proc.Kill();proc.WaitForExit();throw new OperationCanceledException(T("Local request cancelled."));
                }
            }
            proc.WaitForExit();
            return proc.ExitCode;
        }
    }
}

// Only paint complete cells. Resizing preserves the phase of every existing stream.
sealed class MatrixPanel : FlowLayoutPanel {
    const string Glyphs="0123456789ABCDEF<>+=*:{}";
    readonly Font glyph=new Font(FontFamily.GenericMonospace,14,FontStyle.Bold,GraphicsUnit.Pixel);
    readonly Timer clock=new Timer{Interval=90};
    int tick;
    public bool Active {get;private set;}
    public MatrixPanel(){
        DoubleBuffered=true;ResizeRedraw=true;BackColor=Color.Black;
        clock.Tick+=(s,e)=>{tick++;Invalidate();};
    }
    [System.Runtime.InteropServices.DllImport("user32.dll",EntryPoint="SystemParametersInfoW")]
    static extern bool SystemParametersInfo(uint action,uint param,out int value,uint flags);
    static bool AllowMotion(){
        // SPI_GETCLIENTAREAANIMATION follows the Windows accessibility preference.
        int enabled;
        return Environment.OSVersion.Platform!=PlatformID.Win32NT ||
            !SystemParametersInfo(0x1042,0,out enabled,0) || enabled!=0;
    }
    public void SetMotion(bool enabled,bool play){
        Active=enabled;
        clock.Enabled=enabled && play && AllowMotion();
        Invalidate();
    }
    protected override void OnPaint(PaintEventArgs e){
        base.OnPaint(e);
        if(!Active)return;
        const int dx=21,dy=18;
        int rows=ClientSize.Height/dy,cols=ClientSize.Width/dx;
        var covered=Controls.Cast<Control>().Select(c=>c.Bounds).ToArray();
        using(var brush=new SolidBrush(Color.Black)){
            for(int col=0;col<cols;col++){
                int seed=(col*col*37+col*131+417)%997,length=9+seed%13;
                for(int head=(tick/(1+seed%3)+seed)%55; head<rows+length; head+=55){
                    for(int i=Math.Max(0,head-rows+1);i<length && i<=head;i++){
                        int row=head-i,code=(seed*23+row*row*19+row*73+(tick+seed+row)/13*7)%Glyphs.Length;
                        var cell=new Rectangle(col*dx,row*dy,dx,dy);
                        bool blocked=false;
                        foreach(var rect in covered)if(rect.IntersectsWith(cell)){blocked=true;break;}
                        if(blocked)continue;
                        brush.Color=i==0?Color.FromArgb(88,197,148):Color.FromArgb(130*(length-i)/length,22,237,115);
                        e.Graphics.DrawString(Glyphs[code].ToString(),glyph,brush,col*dx+5,row*dy,StringFormat.GenericTypographic);
                    }
                }
            }
        }
    }
    protected override void Dispose(bool disposing){
        if(disposing){clock.Dispose();glyph.Dispose();}
        base.Dispose(disposing);
    }
}

sealed class Window : Form {
    static readonly Color Ink=Color.Black,PanelColor=Color.FromArgb(9,23,18),
        FocusColor=Color.FromArgb(17,60,42),Mint=Color.FromArgb(108,235,206),
        Muted=Color.FromArgb(188,213,201),White=Color.FromArgb(245,249,255);
    readonly FlowLayoutPanel nav=new FlowLayoutPanel();
    readonly MatrixPanel body=new MatrixPanel();
    readonly CheckBox rain=new CheckBox{Text=T("Matrix effect"),Width=184,Height=35,ForeColor=Mint,Margin=new Padding(15,0,0,0)};
    readonly string setting=Path.Combine(DesktopPaths.LocalData,"App-Verbund","Phi","matrix.json");
    bool contrast,reduce;
    volatile bool stopRequested;
    readonly List<string> chatLog=new List<string>();
    void PreviewImage(string path,PictureBox box){
        try{
            if(!File.Exists(path)||new FileInfo(path).Length>32*1024*1024)throw new InvalidDataException(T("Image missing or larger than 32 MiB."));
            using(var stream=File.OpenRead(path))
            using(var image=Image.FromStream(stream,false,false)){
                if((long)image.Width*image.Height>50000000)throw new InvalidDataException(T("Image too large to preview."));
                var preview=new Bitmap(image,new Size(600,Math.Max(1,Math.Min(1200,(int)(600.0*image.Height/image.Width)))));
                var old=box.Image;box.Image=preview;if(old!=null)old.Dispose();
            }
        }catch(Exception e){status.Text=(T("Preview:")+" ")+e.Message;}
    }
    static int zoom=100;
    string Preferences {get{return Path.Combine(Path.GetDirectoryName(setting),"accessibility.json");}}
    void SetDisplay(bool save){
        if(save){
            try{
                Directory.CreateDirectory(Path.GetDirectoryName(setting));
                File.WriteAllText(Preferences,new JavaScriptSerializer().Serialize(new {contrast,reduce,zoom}));
            } catch(Exception err) when(err is IOException || err is UnauthorizedAccessException){status.Text=err.Message;}
        }
        bool high=contrast||SystemInformation.HighContrast;
        nav.Width=Math.Min(ClientSize.Width/2,232+(zoom-100));
        nav.BackColor=high?Color.Black:PanelColor;
        foreach(Control tab in nav.Controls){
            tab.Width=nav.Width-40;
            tab.Font=F(tab==nav.Controls[0]?15:10,true);
            tab.Height=Math.Max(42,TextRenderer.MeasureText(tab.Text,tab.Font,new Size(tab.Width-12,0),TextFormatFlags.WordBreak).Height+16);
            if(!high){
                tab.BackColor=tab is Button && tabs.IndexOf((Button)tab)==currentPage?FocusColor:PanelColor;
                tab.ForeColor=White;
                if(tab is Button)((Button)tab).FlatAppearance.BorderSize=0;
            }
        }
        output.BackColor=high?Color.Black:Ink;output.ForeColor=White;
        status.BackColor=high?Color.Black:Ink;status.ForeColor=high?Color.White:Mint;
        body.BackColor=Color.Black;
        foreach(Control c in Descendants(this)){
            if(high){
                c.BackColor=Color.Black;c.ForeColor=Color.White;
                if(c is Button)((Button)c).FlatAppearance.BorderSize=1;
            }
            if(c is TextBox || c is ComboBox || c is CheckBox)c.Font=F(10);
        }
        Animate();
    }
    static IEnumerable<Control> Descendants(Control self){
        foreach(Control child in self.Controls){
            yield return child;
            foreach(Control c in Descendants(child))yield return c;
        }
    }
    void Animate(){body.SetMotion(rain.Checked && !contrast && !reduce && !SystemInformation.HighContrast,!running && Visible && WindowState!=FormWindowState.Minimized);}
    void SaveRain(object sender,EventArgs args){
        try {
            Directory.CreateDirectory(Path.GetDirectoryName(setting));
            File.WriteAllText(setting,rain.Checked?"true":"false");
        } catch(Exception e) when(e is IOException || e is UnauthorizedAccessException){
            rain.CheckedChanged-=SaveRain;rain.Checked=!rain.Checked;rain.CheckedChanged+=SaveRain;
            MessageBox.Show(this,(T("Could not save setting.")+" ")+e.Message);
        }
        Animate();
    }
    readonly TextBox output=new TextBox();
    readonly Label status=new Label();
    readonly List<Button> tabs=new List<Button>();
    readonly Dictionary<string,string> state=new Dictionary<string,string>();
    bool running;
    static Font F(float size,bool bold=false) {return new Font("Segoe UI",size*zoom/100f,bold?FontStyle.Bold:FontStyle.Regular);}
    static Button Btn(string name,Action action,int width=210,bool primary=false){
        var b=new Button{UseMnemonic=false,Text=name,Width=width,Height=42,FlatStyle=FlatStyle.Flat,Font=F(10,true),
          BackColor=primary?Mint:PanelColor,ForeColor=primary?Ink:White,Cursor=Cursors.Hand,Margin=new Padding(4)};
        b.FlatAppearance.BorderSize=0;
        b.AccessibleName=name.Trim();
        b.GotFocus+=(s,e)=>{b.FlatAppearance.BorderColor=Color.Gold;b.FlatAppearance.BorderSize=3;};
        b.LostFocus+=(s,e)=>b.FlatAppearance.BorderSize=SystemInformation.HighContrast?1:0;
        b.Click+=(s,e)=>action();
        return b;
    }
    static Label LabelFor(string text,int w,int h,float size=10,bool bold=false,Color? c=null){
        return new Label{Tag=h,Text=text,Size=new Size(w,h),Font=F(size,bold),ForeColor=c??Muted,
            TextAlign=ContentAlignment.MiddleLeft,Margin=new Padding(5,3,5,3),UseMnemonic=false};
    }
    int W {get{return Math.Max(260,body.ClientSize.Width-34);}}
    bool sizing;
    void Reflow(){
        if(sizing || body.ClientSize.Width<=0)return;
        sizing=true;
        body.SuspendLayout();
        try {
            int width=W;
            foreach(Control item in body.Controls){
                var line=item as FlowLayoutPanel;
                if(line==null){
                    item.Width=width;
                    var label=item as Label;
                    if(label!=null){
                        var size=TextRenderer.MeasureText(label.Text,label.Font,new Size(width-4,0),TextFormatFlags.WordBreak|TextFormatFlags.NoPrefix);
                        label.Width=Math.Min(width,size.Width+8);
                        label.Height=Math.Max((int)label.Tag,size.Height+8);
                    }
                    continue;
                }
                int x=0,h=0,max=0;
                foreach(Control child in line.Controls){
                    if(child is Label){
                        int remaining=width-x-16;
                        child.Width=Math.Min(remaining<165?width-16:remaining,TextRenderer.MeasureText(child.Text,child.Font).Width+8);
                        var sz=TextRenderer.MeasureText(child.Text,child.Font,new Size(child.Width-5,0),TextFormatFlags.WordBreak|TextFormatFlags.NoPrefix);
                        child.Height=Math.Max(41,sz.Height+10);
                    } else if(child is TextBox){child.Width=Math.Max(145,width-167);}
                    else if(child is Button || child is CheckBox){
                        child.AutoSize=false;
                        child.Width=Math.Min(width-14,Math.Max(child.Width,TextRenderer.MeasureText(child.Text,child.Font).Width+38));
                        child.Height=Math.Max(42,TextRenderer.MeasureText(child.Text,child.Font,new Size(child.Width-30,0),TextFormatFlags.WordBreak).Height+20);
                    }
                    int w=child.Width+child.Margin.Horizontal;
                    if(x+w>width){x=0;h+=max;max=0;}
                    x+=w;max=Math.Max(max,child.Height+child.Margin.Vertical);
                }
                line.Width=h>0?width:Math.Min(width,x+1);
                line.Height=h+max+3;
            }
        } finally {body.ResumeLayout(true);sizing=false;}
    }
    void ApplyDirection(){
        // Dock explicitly so forms keep their current native handle and input state.
        bool rtl=Current==3;
        RightToLeft=rtl?RightToLeft.Yes:RightToLeft.No;
        nav.Dock=rtl?DockStyle.Right:DockStyle.Left;
        output.RightToLeft=RightToLeft.No;

    }
    void LanguagePicker(){
        Info(T("General"));
        Info(T("Language"),28);
        var picker=new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList,Width=W,BackColor=PanelColor,ForeColor=White,AccessibleName=T("Interface language")};
        // Keep the active language legible when switching a live form to RTL.
        picker.DrawMode=DrawMode.OwnerDrawFixed;
        picker.FontChanged+=(s,e)=>picker.ItemHeight=picker.Font.Height+6;
        picker.Font=F(10);
        picker.DrawItem+=(sender,args)=>{
            args.DrawBackground();
            int index=args.Index<0?Current:args.Index;
            var flags=TextFormatFlags.VerticalCenter|TextFormatFlags.SingleLine|TextFormatFlags.NoPrefix;
            if(Codes[index]=="ar")flags|=TextFormatFlags.RightToLeft|TextFormatFlags.Right;
            TextRenderer.DrawText(args.Graphics,Names[index],picker.Font,args.Bounds,args.ForeColor,flags);
            args.DrawFocusRectangle();
        };
        picker.Items.AddRange(Names);
        picker.SelectedIndex=Current;
        picker.SelectedIndexChanged+=(s,e)=>{
            int next=picker.SelectedIndex;
            if(next<0||next==Current)return;
            try{
                bool initial=output.Text==T("Choose a tool. Results and notes appear here.");
                SaveLanguage(next);
                BeginInvoke(new Action(()=>{
                    ApplyDirection();
                    foreach(var entry in navNames){
                        entry.Key.Text=T(entry.Value);
                        entry.Key.AccessibleName=entry.Key.Text;
                    }
                    if(initial)output.Text=T("Choose a tool. Results and notes appear here.");
                    output.AccessibleName=T("Output");
                    status.AccessibleName=T("Job status");
                    status.Text=T("OUTPUT / Ready");
                    Page(8,true);
                    if(body.Controls.Count>4)body.Controls[4].Focus();
                }));
            }catch(Exception err) when(err is IOException||err is UnauthorizedAccessException){
                picker.SelectedIndex=Current;status.Text=T("Could not save setting.");
            }
        };
        body.Controls.Add(picker);
    }
    readonly Dictionary<Button,string> navNames=new Dictionary<Button,string>();
    Button NavigationButton(string key,Action action){
        var b=Btn(T(key),action,193);
        navNames.Add(b,key);
        return b;
    }
    public Window(){
        try{
            if(File.Exists(Preferences)){
                var a=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(File.ReadAllText(Preferences));
                contrast=(bool)a["contrast"];reduce=(bool)a["reduce"];zoom=Math.Max(100,Math.Min(200,(int)a["zoom"]));
            }
        } catch(Exception){zoom=100;contrast=reduce=false;}
        Text="Phi Silica RTX   ·   Windows AI"; Size=new Size(1210,850);MinimumSize=new Size(620,490);
        StartPosition=FormStartPosition.CenterScreen; BackColor=Ink;ForeColor=White;Font=F(10);
        AutoScaleMode=AutoScaleMode.Dpi;
        var right=new TableLayoutPanel{Dock=DockStyle.Fill,RowCount=3,ColumnCount=1,Padding=new Padding(20,12,20,12)};
        right.ColumnStyles.Add(new ColumnStyle(SizeType.Percent,100));
        right.RowStyles.Add(new RowStyle(SizeType.Percent,67));
        right.RowStyles.Add(new RowStyle(SizeType.Absolute,36));
        right.RowStyles.Add(new RowStyle(SizeType.Percent,33));
        body.Dock=DockStyle.Fill; body.FlowDirection=FlowDirection.TopDown;body.WrapContents=false;body.AutoScroll=true;
        output.AccessibleName=T("Output");status.AccessibleName=T("Job status");
        status.Dock=DockStyle.Fill;status.TextAlign=ContentAlignment.MiddleLeft;status.ForeColor=Mint;
        status.Text=T("OUTPUT / Ready");
        output.Dock=DockStyle.Fill;output.BorderStyle=BorderStyle.FixedSingle;output.Multiline=true;output.ReadOnly=true;
        output.ScrollBars=ScrollBars.Vertical;output.BackColor=PanelColor;output.ForeColor=White;output.Font=F(10);
        output.Text=T("Choose a tool. Results and notes appear here.");
        right.Controls.Add(body,0,0);right.Controls.Add(status,0,1);right.Controls.Add(output,0,2);
        nav.Dock=DockStyle.Left;nav.Width=232;nav.WrapContents=false;nav.AutoScroll=true;nav.FlowDirection=FlowDirection.TopDown;
        nav.Padding=new Padding(8,20,3,12);nav.BackColor=PanelColor;
        nav.Controls.Add(LabelFor("  Phi Silica RTX",194,40,17,true,Mint));
        nav.Controls.Add(LabelFor("   WINDOWS AI     /     1.2.16",190,42,9,true));
        string[] pages={"Overview","Chat","Text tools","Text recognition","Media","Models & apps","Diagnostics","Windows","Settings"};
        for(int i=0;i<pages.Length;i++){
            int index=i;
            var b=NavigationButton(pages[i],()=>Page(index));
            b.TextAlign=ContentAlignment.MiddleLeft;tabs.Add(b);nav.Controls.Add(b);
        }
        var copy=NavigationButton("Copy output",()=>{if(output.TextLength>0)Clipboard.SetText(output.Text);});
        copy.ForeColor=Mint;nav.Controls.Add(copy);
        nav.Controls.Add(NavigationButton("Clear output",()=>output.Clear()));

        try {rain.Checked=!File.Exists(setting) || File.ReadAllText(setting).Trim()!="false";}
        catch(Exception e) when(e is IOException || e is UnauthorizedAccessException){rain.Checked=true;}
        rain.CheckedChanged+=SaveRain;
        body.ClientSizeChanged+=(s,e)=>Reflow();
        Resize+=(s,e)=>Animate();
        VisibleChanged+=(s,e)=>Animate();
        Shown+=(s,e)=>{Page(0);Animate();};
        FormClosing+=(s,e)=>{if(running){e.Cancel=true;MessageBox.Show(this,T("Wait for the current operation to finish."));}};
        Controls.Add(right);Controls.Add(nav);ApplyDirection();
        nav.Controls.Add(NavigationButton("Back",()=>{if(history.Count>0)Page(history.Pop(),true);}));
        if(Environment.GetEnvironmentVariable("APP_CONTROL_NAVIGATION")=="desktop"){
            heartbeat.Tick+=(s,e)=>PollNavigation();heartbeat.Start();
            FormClosed+=(s,e)=>heartbeat.Dispose();
        }
    }
    void Info(string t,int height=34){body.Controls.Add(LabelFor(t,W,height));}
    void Title(string title,string text){
        body.Controls.Add(LabelFor(title,W,52,21,true,White)); Info(text,48);
    }
    void Row(params Control[] items){
        var row=new FlowLayoutPanel{Height=53,Width=W,WrapContents=true,Margin=Padding.Empty};
        row.Controls.AddRange(items);body.Controls.Add(row);
    }
    ComboBox SelectBox(string key,string title,string[] choices){
        Info(title,23);
        var c=new ComboBox{DropDownStyle=ComboBoxStyle.DropDownList,Width=W,BackColor=PanelColor,ForeColor=White,FlatStyle=FlatStyle.Flat};
        if(key!="snapshot" && key!="scale"){
            c.FormattingEnabled=true;
            c.Format+=(s,e)=>{if(e.ListItem is string)e.Value=Choice((string)e.ListItem);};
        }
        c.AccessibleName=title; c.Items.AddRange(choices); c.SelectedItem=state.ContainsKey(key)?state[key]:choices[0];
        c.SelectedIndexChanged+=(s,e)=>state[key]=Convert.ToString(c.SelectedItem);body.Controls.Add(c);return c;
    }
    TextBox Field(string key,string title,int height=30){
        Info(title,23);
        var t=new TextBox{Width=W,Height=height,Multiline=height>40,ScrollBars=height>40?ScrollBars.Vertical:ScrollBars.None,
            ForeColor=White,BackColor=PanelColor,BorderStyle=BorderStyle.FixedSingle,Text=state.ContainsKey(key)?state[key]:""};
        t.AccessibleName=title; t.TextChanged+=(s,e)=>state[key]=t.Text;body.Controls.Add(t);return t;
    }
    TextBox FileField(string key,string label,bool save=false){
        var field=Field(key,label);body.Controls.Remove(field);field.Width=W-167;field.Margin=new Padding(4,11,4,0);
        Row(field,Btn("Durchsuchen …",()=>{
            using(FileDialog d=save?(FileDialog)new SaveFileDialog():new OpenFileDialog()){
                d.Title=label;d.RestoreDirectory=true;if(d.ShowDialog(this)==DialogResult.OK)field.Text=d.FileName;
            }
        },136));return field;
    }
    int currentPage;
    readonly Stack<int> history=new Stack<int>();
    readonly string session=Guid.NewGuid().ToString("N");
    readonly List<object> events=new List<object>();
    readonly string[] routes={"home","chat","text","ocr","media","models","diagnostics","windows","settings"};
    readonly System.Windows.Forms.Timer heartbeat=new System.Windows.Forms.Timer{Interval=800};
    void PollNavigation(){
        if(IsDisposed||!Visible||!Enabled)return;
        try{
            var dir=Path.Combine(DesktopPaths.LocalData,"App-Verbund","Navigation","phi");
            Directory.CreateDirectory(dir);
            var json=new JavaScriptSerializer();
            if(!running)foreach(var path in Directory.GetFiles(dir,"*.request").OrderBy(f=>File.GetLastWriteTimeUtc(f))){
                try{
                    if(new FileInfo(path).Length>1024 || (File.GetAttributes(path)&FileAttributes.ReparsePoint)!=0)continue;
                    var item=json.Deserialize<Dictionary<string,object>>(File.ReadAllText(path));
                    if((string)item["session"]!=session||Convert.ToInt64(item["expires"])<DateTimeOffset.UtcNow.ToUnixTimeSeconds())continue;
                    var target=(string)item["route"];
                    int index=Array.IndexOf(routes,target=="settings.update"?"settings":target);
                    if(target=="back"){if(history.Count>0)Page(history.Pop(),true);}
                    else if(index>=0)Page(index); else continue;
                    if(target=="settings.update")body.ScrollControlIntoView(updateApproval.Parent);
                    events.Add(new {event_id=item["event_id"],status="applied"});
                    if(events.Count>20)events.RemoveAt(0);
                    break;
                }finally{File.Delete(path);}
            }
            string statePath=Path.Combine(dir,"current.json");
            var tmp=Path.Combine(dir,Guid.NewGuid().ToString("N")+".tmp");
            File.WriteAllText(tmp,json.Serialize(new {session,events,attached=true,route=routes[currentPage]}));
            if(File.Exists(statePath))File.Replace(tmp,statePath,null);else File.Move(tmp,statePath);
        }catch(Exception){status.Text=T("Navigation temporarily unavailable.");}
    }
    void Page(int index,bool back=false){
        if(index!=currentPage && !back){if(history.Count>=100)history.Clear();history.Push(currentPage);}
        currentPage=index;
        body.SuspendLayout();while(body.Controls.Count>0)body.Controls[0].Dispose();body.AutoScrollPosition=Point.Empty;
        for(int i=0;i<tabs.Count;i++){
            tabs[i].BackColor=i==index?FocusColor:PanelColor;tabs[i].ForeColor=i==index?Mint:Muted;
        }
        if(index==0){
            Title(T("What would you like to do?"),T("Start with an installed model or use Diagnostics to check which components are available on this PC."));
            string[] hints={"",T("Ask a local model a question"),T("Summarize, rewrite and structure text"),T("Read text from a local image"),T("Transcribe audio and edit images"),T("Choose and set up AI components"),T("Check Windows and local models"),T("Open Windows apps and restore settings")};
            for(int i=1;i<hints.Length;i++){int target=i;Row(Btn(tabs[i].Text.Trim(),()=>Page(target),190,i==1),LabelFor(hints[i],W-222,41));}
        } else if(index==1){
            Title(T("Chat"),T("Ask an installed model a question. Auto chooses an available local provider."));
            var model=SelectBox("backend",T("Model or provider"),Engine.Backends);
            var device=SelectBox("device",T("Windows ML for Phi-3 and Phi-4"),new[]{"Auto","dml","cpu"});
            var q=Field("question",T("Your question"),115);
            Row(Btn(T("Send"),()=>Run("Ask","Prompt",q.Text,"Backend",Convert.ToString(model.SelectedItem),"ComputeBackend",Convert.ToString(device.SelectedItem)),150,true),
                Btn(T("Open model window"),()=>Run("Open","Backend",Convert.ToString(model.SelectedItem)),200));
            Row(Btn(T("Compare models"),()=>Compare(q.Text,Convert.ToString(device.SelectedItem)),238));
            Row(Btn(T("Session history"),()=>output.Text=String.Join(Environment.NewLine,chatLog)),
                Btn(T("Clear history"),()=>{chatLog.Clear();q.Clear();output.Clear();status.Text=T("Session history cleared."); }));
            Info(T("History stays in this window. Only the current question is sent with each request."),60);
            Info(T("Compare the same question on Phi-3 and Phi-4 in sequence. Only installed models are used."),60);
        } else if(index==2){
            Title(T("Text tools"),T("Windows AI processes your text using the local Windows interface."));
            var op=SelectBox("op",T("Function"),Engine.TextModes);
            var text=Field("text",T("Input"),100);
            var extra=Field("extra",T("JSON schema for structured output or follow-up question for context"),55);
            Row(Btn(T("Run"),()=>{
                if(Convert.ToString(op.SelectedItem)=="structured"){
                    try{
                        var schema=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(extra.Text);
                        if(schema==null || !schema.ContainsKey("type"))throw new FormatException(T("Missing type field."));
                        if(schema.ContainsKey("properties") && !(schema["properties"] is Dictionary<string,object>))throw new FormatException(T("The properties field must be an object."));
                    }catch(Exception err){status.Text=(T("JSON schema:")+" ")+err.Message;extra.Focus();return;}
                }
                Run("Text","Operation",Convert.ToString(op.SelectedItem),"Prompt",text.Text,
                "Schema",Convert.ToString(op.SelectedItem)=="structured"?extra.Text:"","FollowUp",Convert.ToString(op.SelectedItem)=="context"?extra.Text:"");},180,true));
        } else if(index==3){
            Title(T("Text recognition"),T("Read text from an image with Windows OCR. The original file stays unchanged."));
            var file=FileField("ocr",T("Local image file"));
            Row(Btn(T("Recognize text"),()=>Run("OCR","InputFile",file.Text),180,true));
        } else if(index==4){
            Title(T("Media"),T("Transcribe audio, remove backgrounds, enlarge images or erase masked areas."));
            var tool=SelectBox("tool",T("Tool"),Engine.Media);
            var input=FileField("media",T("Source file"));var dest=FileField("output",T("New output file"),true);
            var mask=FileField("mask",T("Eraser mask"));
            var lang=SelectBox("language",T("Transcription language"),Engine.Languages);
            Row(Btn(T("Process"),()=>Run("Media","Tool",Convert.ToString(tool.SelectedItem),"InputFile",input.Text,"OutputFile",dest.Text,
                "Mask",Convert.ToString(tool.SelectedItem)=="erase"?mask.Text:"","Language",Convert.ToString(lang.SelectedItem)),170,true));
            var before=new PictureBox{Width=245,Height=170,SizeMode=PictureBoxSizeMode.Zoom,AccessibleName=T("Original")};
            var after=new PictureBox{Width=245,Height=170,SizeMode=PictureBoxSizeMode.Zoom,AccessibleName=T("Result")};
            foreach(var box in new[]{before,after})box.Disposed+=(s,e)=>{if(box.Image!=null)box.Image.Dispose();};
            Row(Btn(T("Show original"),()=>PreviewImage(input.Text,before)),Btn(T("Show result"),()=>PreviewImage(dest.Text,after)));
            Row(before,after);
            Row(Btn(T("Multiple files…"),async ()=>{
                if(running||Convert.ToString(tool.SelectedItem)=="erase"){MessageBox.Show(this,T("Process masked images individually."));return;}
                using(var picker=new OpenFileDialog{Multiselect=true,RestoreDirectory=true})
                using(var folder=new FolderBrowserDialog()){
                    if(picker.ShowDialog(this)!=DialogResult.OK||folder.ShowDialog(this)!=DialogResult.OK)return;
                    var jobs=new List<Dictionary<string,object>>();
                    foreach(var path in picker.FileNames){
                        var name=Path.GetFileName(path)+"-"+Convert.ToString(tool.SelectedItem)+(Convert.ToString(tool.SelectedItem)=="speech"?".txt":".png");
                        var destination=Path.Combine(folder.SelectedPath,name);
                        if(File.Exists(destination)||jobs.Any(j=>String.Equals(j["OutputFile"].ToString(),destination,StringComparison.OrdinalIgnoreCase))){
                            MessageBox.Show(this,(T("Output name already in use:")+" ")+name);return;
                        }
                        jobs.Add(new Dictionary<string,object>{{"Action","Media"},{"Gui",true},{"Tool",Convert.ToString(tool.SelectedItem)},{"InputFile",path},{"OutputFile",destination},{"Language",Convert.ToString(lang.SelectedItem)}});
                    }
                    if(MessageBox.Show(this,jobs.Count+(" "+T("files to process?")),Text,MessageBoxButtons.YesNo)==DialogResult.Yes)await RunList(jobs);
                }
            }));
        } else if(index==5){
            Title(T("Models & apps"),T("Choose components to set up. Models and third-party apps may require additional downloads and licenses."));
            var list=new CheckedListBox{Width=W,Height=220,CheckOnClick=true,BackColor=PanelColor,ForeColor=White,BorderStyle=BorderStyle.None};
            list.Items.AddRange(Engine.Models);body.Controls.Add(list);
            string preset=Path.Combine(Path.GetDirectoryName(setting),"selection-v1.txt");
            if(File.Exists(preset)){
                var saved=File.ReadAllLines(preset);
                for(int i=0;i<list.Items.Count;i++)list.SetItemChecked(i,saved.Contains(list.Items[i].ToString()));
            }
            Row(Btn(T("Save selection"),()=>{
                Directory.CreateDirectory(Path.GetDirectoryName(setting));
                File.WriteAllLines(preset,list.CheckedItems.Cast<string>());status.Text=T("Selection saved.");
            }));
            Row(Btn(T("Install selection"),()=>Run("Setup","Components",String.Join(",",list.CheckedItems.Cast<string>())),200,true),
                Btn(T("View plan"),()=>Run("Plan","Components",String.Join(",",list.CheckedItems.Cast<string>())),150));
        } else if(index==6){
            Title(T("Diagnostics"),T("The system check reads the current status. Model tests may run local inference and use the GPU."));
            Row(Btn(T("Check system"),()=>Run("Check"),176,true),Btn(T("Test models"),()=>Run("Verify"),176));
            Row(Btn(T("Check runtime"),CheckRuntimeApproval,200));
            Info(T("Windows AI, WinML and media runtimes are independent of the PyTorch matrix test profile."),60);
            string shared=Environment.GetEnvironmentVariable("APP_CONTROL_ENV_HOME")??Path.Combine(DesktopPaths.LocalData,"App-Verbund","Envs");
            string profile=Path.Combine(shared,"torch-2.17.0.dev20261228-cu135-cp314-win64-v1");
            bool installed=File.Exists(Path.Combine(profile,"profile.lock"))&&File.Exists(Path.Combine(profile,"Scripts","python.exe"));
            Info((T("Shared CUDA profile /")+"   ")+(installed?T("Present · Check GPU in the model studio"):T("Not set up · Optional for Phi")),52);
        } else {
            if(index==8){
                Title(T("Settings"),T("Appearance, accessibility, models and updates for this app"));
                LanguagePicker();
                Info(T("Appearance"));
                var motion=new CheckBox{Text=T("Matrix effect"),Checked=rain.Checked,Width=190,Height=38,ForeColor=Mint};
                motion.CheckedChanged+=(s,e)=>rain.Checked=motion.Checked;
                Row(motion);
                Info(T("Accessibility"));
                var quiet=new CheckBox{Text=T("Reduce motion"),Checked=reduce,AutoSize=true};
                var high=new CheckBox{Text=T("High contrast"),Checked=contrast,AutoSize=true};
                Row(quiet,high);
                var scale=SelectBox("scale",T("Text size"),new[]{"100 %","125 %","150 %","175 %","200 %"});
                scale.SelectedItem=zoom+" %";
                quiet.CheckedChanged+=(s,e)=>{reduce=quiet.Checked;SetDisplay(true);};
                high.CheckedChanged+=(s,e)=>{contrast=high.Checked;RestartView();};
                scale.SelectedIndexChanged+=(s,e)=>{zoom=100+25*scale.SelectedIndex;RestartView();};
                Info(T("AI & models"));
                SelectBox("backend",T("Chat model or provider"),Engine.Backends);
                SelectBox("device",T("Windows ML for Phi-3 and Phi-4"),new[]{"Auto","dml","cpu"});
                Info(T("This selection applies to this session. Installed components stay unchanged."),52);
                Info(T("Update"));
                Info(T("Check online for a stable version. Review the output before installing."),56);
                var approval=new CheckBox{Text=T("Install reviewed version and close the app"),AutoSize=true,Enabled=false};
                var install=Btn(T("Install update"),()=>{if(approval.Checked)OnlineUpdate("install");},215);
                approval.CheckedChanged+=(s,e)=>install.Enabled=approval.Checked && approval.Enabled;
                install.Enabled=false; updateTarget=null;updateButton=install;updateApproval=approval;
                Row(Btn(T("Check for updates"),()=>OnlineUpdate("check"),240,true),install);
                Row(approval);
                Info(T("About"));
                var proof=LabelFor("Phi Silica RTX · Version 1.2.16 · GitHub Releases",W,70);
                body.Controls.Add(proof);
                ReadReceipt(proof);
            } else {
            Title("Windows",T("Open installed apps or check system status before restoring."));
            Row(Btn(T("Installed apps"),()=>Run("Apps"),180),Btn(T("Check system"),()=>Run("Check"),180));
            Info(T("Restoring may change Windows services and previously saved settings."),58);
            var folder=Path.Combine(DesktopPaths.LocalData,"PhiSilicaRTXApp","backups");
            var files=Directory.Exists(folder)?Directory.GetFiles(folder,"windows-ai-*.json").Select(f=>Path.GetFileName(f)).OrderByDescending(n=>n).ToArray():new string[0];
            if(files.Length==0)Info(T("No backups yet."));
            else{
                var file=SelectBox("snapshot",T("Backup"),files);
                var group=SelectBox("group",T("Scope"),new[]{"All","Services","Filters","Privacy"});
                Row(Btn(T("Review changes"),()=>Run("RestoreSnapshot","SnapshotName",file.Text,"RestoreGroup",Convert.ToString(group.SelectedItem),"PreviewOnly","true")),
                    Btn(T("Restore"),()=>Run("RestoreSnapshot","SnapshotName",file.Text,"RestoreGroup",Convert.ToString(group.SelectedItem))));
            }
            }
        }
        body.ResumeLayout(true);SetDisplay(false);Reflow();
    }
    void RestartView(){
        SetDisplay(true);
        BeginInvoke(new Action(()=>{ Page(8); status.Text=T("Display settings saved."); }));
    }
    string updateTarget,reviewId;
    Button updateButton;
    CheckBox updateApproval;
    async void ReadReceipt(Label label){
        try{
            var result=await Task.Run(()=>Engine.OnlineUpdate(new {action="status"}));
            if(!label.IsDisposed){label.Text=(string)result["message"];Reflow();}
        }catch(Exception){if(!label.IsDisposed)label.Text+=(" "+T("· Verification unavailable"));}
    }
    async void OnlineUpdate(string action){
        if(running)return;
        bool install=action=="install";
        if(install && (updateTarget==null || !updateApproval.Checked))return;
        updateApproval.Checked=false;updateApproval.Enabled=false;
        running=true;Animate();body.Enabled=false;nav.Enabled=false;updateButton.Enabled=false;
        status.Text=install?T("Downloading and verifying update…"):T("Checking GitHub…");output.Clear();
        bool close=false;
        try{
            var result=await Task.Run(()=>Engine.OnlineUpdate(new {action,target=updateTarget,review_id=reviewId,confirmed=install}));
            output.Text=(string)result["message"];
            status.Text=T("Update");
            close=(string)result["state"]=="handoff";
            if(!close && (bool)result["available"]){
                updateTarget=(string)result["target"];
                reviewId=(string)result["review_id"];
                updateApproval.Enabled=true;
            }
        }catch(Exception e){status.Text=T("Update failed");output.Text=e.Message;}
        finally{running=false;Animate();body.Enabled=true;nav.Enabled=true;}
        if(close)Close();
    }
    async void Compare(string prompt,string device){
        if(running || String.IsNullOrWhiteSpace(prompt))return;
        var jobs=new List<Dictionary<string,object>>();
        foreach(string name in new[]{"Phi3","Phi4"})jobs.Add(new Dictionary<string,object>{{"Action","Ask"},{"Backend",name},{"ComputeBackend",device},{"Prompt",prompt},{"Gui",true}});
        await RunList(jobs);
    }
    async Task RunList(List<Dictionary<string,object>> jobs){
        running=true;Animate();stopRequested=false;body.Enabled=nav.Enabled=false;output.Clear();
        var stop=Btn(T("Cancel after this step"),()=>stopRequested=true,285);
        var host=(TableLayoutPanel)status.Parent;host.Controls.Remove(status);host.Controls.Add(stop,0,1);stop.Height=30;
        int done=0,errors=0;
        try{
            foreach(var args in jobs){
                if(stopRequested)break;
                output.AppendText(String.Format("\r\n{0}/{1} · {2}\r\n",++done,jobs.Count,args.ContainsKey("Backend")?args["Backend"]:Path.GetFileName((string)args["InputFile"])));
                var timer=Stopwatch.StartNew();
                try{
                    int code=await Task.Run(()=>Engine.Execute(args,t=>BeginInvoke(new Action(()=>output.AppendText(t+Environment.NewLine)))));
                    if(code!=0)errors++;
                    output.AppendText(String.Format("Status {0} · {1:N2} s\r\n",code,timer.Elapsed.TotalSeconds));
                }catch(Exception e){errors++;output.AppendText(e.Message+Environment.NewLine);}
            }
        }finally{
            stop.Dispose();host.Controls.Add(status,0,1);running=false;Animate();body.Enabled=nav.Enabled=true;
            status.Text=String.Format(T("{0}/{1} completed · {2} errors"),done,jobs.Count,errors);
        }
    }
    static string ReadRuntimeApproval(){
        var start=new ProcessStartInfo(typeof(Engine).Assembly.Location,"--cli capabilities");
        start.UseShellExecute=false;
        start.CreateNoWindow=true;
        start.RedirectStandardOutput=start.RedirectStandardError=true;
        using(var process=Process.Start(start)){
            var stdout=process.StandardOutput.ReadToEndAsync();
            var drain=process.StandardError.BaseStream.CopyToAsync(Stream.Null);
            if(!process.WaitForExit(30000)){process.Kill();throw new TimeoutException();}
            if(process.ExitCode!=0 || !Task.WaitAll(new Task[]{stdout,drain},2000))throw new IOException();
            var doc=new JavaScriptSerializer().Deserialize<Dictionary<string,object>>(stdout.Result);
            var result=(Dictionary<string,object>)doc["result"];
            var state=(Dictionary<string,object>)result["sharedSetupV3"];
            string value=(string)state["approval"];
            if((int)state["schema"]!=3 || (string)state["appId"]!="phi" ||
               !new[]{"missing","invalid","approved","unsupported","not-required"}.Contains(value))throw new InvalidDataException();
            return "SharedSetup v3 · "+T(value)+" · "+T((bool)state["verified"]?"Runtime verified":"Runtime not verified");
        }
    }

    async void CheckRuntimeApproval(){
        if(running)return;
        running=true;body.Enabled=nav.Enabled=false;
        try{
            status.Text=T("Checking runtime");
            var summary=await Task.Run(()=>ReadRuntimeApproval());
            if(!IsDisposed){status.Text=summary;output.AppendText(summary+Environment.NewLine);}
        }catch(Exception){if(!IsDisposed)status.Text=T("Runtime not verified");}
        finally{running=false;if(!IsDisposed)body.Enabled=nav.Enabled=true;}
    }

    async void Run(string action,params string[] fields){
        if(running)return;
        var args=new Dictionary<string,object>{{"Action",action},{"Gui",true}};
        for(int i=0;i<fields.Length;i+=2)if(!String.IsNullOrWhiteSpace(fields[i+1]))args[fields[i]]=fields[i+1];
        if((action=="Setup"&&!args.ContainsKey("Components"))||((action=="Text"||action=="Ask")&&!args.ContainsKey("Prompt"))||
          ((action=="Media"||action=="OCR")&&(!args.ContainsKey("InputFile")||!File.Exists((string)args["InputFile"])))||
          (action=="Media"&&(!args.ContainsKey("OutputFile")||File.Exists((string)args["OutputFile"])||((string)args["Tool"]=="erase"&&!args.ContainsKey("Mask"))))){
            MessageBox.Show(this,T("Check your inputs and choose a new media output file."));return;
        }
        if(args.ContainsKey("PreviewOnly"))args["PreviewOnly"]=true;
        if(action=="Setup"||(action=="RestoreSnapshot"&&!args.ContainsKey("PreviewOnly"))){
            string question=action=="Setup"?(T("Selection:")+" ")+args["Components"]+T(". Downloads, installation and registration may be required. Continue?"):T("Restore saved Windows settings?");
            if(MessageBox.Show(this,question,Text,MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2)!=DialogResult.Yes)return;
        }
        running=true;Animate();body.Enabled=false;nav.Enabled=false;output.Clear();status.Text=(T("WORKING /")+"    ")+action;
        bool canStop=action=="Ask"||action=="Text";
        stopRequested=false;
        var stop=Btn(T("Cancel request"),()=>stopRequested=true,250);
        var host=(TableLayoutPanel)status.Parent;
        if(canStop){host.Controls.Remove(status);host.Controls.Add(stop,0,1);stop.Height=30;}
        if(action=="Text" && args.ContainsKey("Operation") && (string)args["Operation"]=="rewrite")
            output.Text=T("Original")+Environment.NewLine+args["Prompt"]+Environment.NewLine+T("Result")+Environment.NewLine;
        try {
            Action<string> log=text=>BeginInvoke(new Action(()=>output.AppendText(text+Environment.NewLine)));
            int code=await Task.Run(()=>Engine.Execute(args,log,()=>canStop && stopRequested));
            if(action=="Ask" && code==0){
                chatLog.Add(args["Backend"]+" · "+args["Prompt"]+Environment.NewLine+output.Text);
                if(chatLog.Count>30)chatLog.RemoveAt(0);
            }
            if(code==0 && (action=="Plan"||action=="Check") && output.TextLength==0)throw new InvalidOperationException(T("No diagnostic output received."));
            status.Text=(code==0?T("COMPLETED"):(T("ERROR /")+"    ")+code)+"    /    "+action;
        }catch(Exception e){status.Text=T("Error");output.AppendText(e.Message);}
        finally{stop.Dispose();if(canStop)host.Controls.Add(status,0,1);running=false;Animate();body.Enabled=true;nav.Enabled=true;}
    }
}

static class Program {
    [STAThread] static int Main(string[] args) {
        if(args.Length>0 && args[0]=="--cli"){
            try {return Engine.Cli(args.Length==1?new[]{"commands"}:args.Skip(1).ToArray());}
            catch(Exception e){Console.Error.WriteLine(e.Message);return 1;}
            finally{Engine.Close();}
        }
        Application.EnableVisualStyles();
        Application.SetCompatibleTextRenderingDefault(false);
        try {Application.Run(new Window());return 0;}
        finally {Engine.Close();}
    }
}
}
