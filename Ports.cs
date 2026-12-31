using System;
using System.IO;
using System.Drawing;
using System.Windows.Forms;
using System.Diagnostics;
using System.Text.RegularExpressions;
using System.Net;
[assembly:System.Reflection.AssemblyVersion("1.2.0.0")]
class Ports:Form {
 static Color bg=Color.FromArgb(13,22,37),card=Color.FromArgb(25,39,61),ink=Color.FromArgb(232,239,249),muted=Color.FromArgb(169,188,213),mint=Color.FromArgb(90,226,181),blue=Color.FromArgb(30,89,151);
 TextBox router,port,pc,section,host,number,preview;
 class SwitchButton : RaisedButton {
  public int SelectedIndex {get;set;}
 }
 SwitchButton protocol,side;
 Panel[] pages=new Panel[3];
 Button[] nav=new Button[3];
 Label hint;
 Button run,copy;
 string action="test";
 T Put<T>(Control p,T c,int x,int y,int w,int h) where T:Control {
  c.SetBounds(x,y,w,h);p.Controls.Add(c);return c;
 }
 Label L(Control p,string s,int x,int y,int w,int h,Color color,int size=10,bool bold=false){
  return Put(p,new Label{Text=s,ForeColor=color,Font=new Font("Segoe UI",size,bold?FontStyle.Bold:FontStyle.Regular)},x,y,w,h);
 }
 Button B(Control p,string s,int x,int y,int w,Action fn,bool primary=false){
  var b=new RaisedButton{Text=s,BackColor=primary?blue:card,ForeColor=ink,FlatStyle=FlatStyle.Flat,Cursor=Cursors.Hand,Font=new Font("Segoe UI",10,FontStyle.Bold)};
  b.Click+=delegate{fn();};return Put(p,b,x,y,w,44);
 }
 TextBox Field(Control p,string label,string value,int x,int y,int w){
  L(p,label,x,y,w,24,muted);
  var t=new TextBox{Text=value,BorderStyle=BorderStyle.FixedSingle,BackColor=Color.FromArgb(35,52,77),ForeColor=ink,Font=new Font("Segoe UI",12)};
  Put(p,t,x,y+26,w,32);t.TextChanged+=delegate{RefreshCommand();};return t;
 }
 SwitchButton Choice(Control p,string label,string[] values,int x,int w){
  L(p,label,x,20,w,24,muted);
  var c=new SwitchButton{Text=values[0]+"   ⇄",FlatStyle=FlatStyle.Flat,BackColor=card,ForeColor=ink,Cursor=Cursors.Hand,Font=new Font("Segoe UI",10,FontStyle.Bold)};
  Put(p,c,x,44,w,38);
  c.Click+=delegate{c.SelectedIndex=1-c.SelectedIndex;c.Text=values[c.SelectedIndex]+"   ⇄";RefreshCommand();};
  return c;
 }
 void Option(Control p,string name,string cmd,int x,int w){
  B(p,name,x,158,w,delegate{SelectAction(p,cmd);}).Tag=cmd;
 }
 void SelectAction(Control p,string cmd){
  action=cmd;
  foreach(Control b in p.Controls)if(b.Tag is string)b.BackColor=(string)b.Tag==cmd?blue:card;
  RefreshCommand();
 }
 void Page(int n){
  for(int i=0;i<3;i++){pages[i].Visible=i==n;nav[i].BackColor=i==n?blue:card;}
  SelectAction(pages[n],new[]{"test","servers","status"}[n]);
 }
 Ports(){
  Text="Podkop Ports  •  1.2.0";ClientSize=new Size(960,640);BackColor=bg;ForeColor=ink;AutoScaleMode=AutoScaleMode.None;
  Font=new Font("Segoe UI",10);StartPosition=FormStartPosition.CenterScreen;FormBorderStyle=FormBorderStyle.FixedSingle;MaximizeBox=false;AutoScroll=true;
  L(this,"Podkop Ports",26,16,370,50,ink,23,true);
  L(this,"OPENWRT    /    SSH    •    1.2.0",31,69,360,25,mint,10,true);
  router=Field(this,"IPv4 роутера","192.168.1.1",448,23,176);
  port=Field(this,"Порт SSH","22",640,23,85);
  section=Field(this,"Секция Podkop","gaming_proxy",741,23,191);
  string[] names={"01    Правило","02    Сервер","03    Управление"};
  for(int i=0;i<3;i++){
   int n=i;nav[i]=B(this,names[i],28+305*i,112,294,delegate{Page(n);});
   pages[i]=Put(this,new Panel{BackColor=card},28,174,904,223);
  }
  Panel p=pages[0];
  pc=Field(p,"IPv4 устройства","",22,20,222);
  protocol=Choice(p,"Протокол",new[]{"UDP","TCP"},264,132);
  side=Choice(p,"Направление",new[]{"Исходный порт","Порт назначения"},416,246);
  number=Field(p,"Порт","3074",682,20,200);
  L(p,"Для Warzone укажите IPv4 игрового ПК, UDP и исходный порт 3074.",22,100,860,36,muted,11);
  Option(p,"Проверить правило","test",22,270);Option(p,"Добавить в черновик","add",310,282);Option(p,"Показать секции","sections",610,272);
  p=pages[1];host=Field(p,"Новый IPv4 сервера","",22,20,262);
  L(p,"Укажите секцию вверху окна. Проверка выполняется на копии. Смена адреса перезапускает Podkop.",310,33,565,72,ink,11);
  L(p,"Для сервера, связанного с резервом GRE, используйте мастер Warzone GRE.",22,108,860,38,muted);
  Option(p,"Серверы","servers",22,196);Option(p,"Проверить IP","server-test",238,196);Option(p,"Сменить IP","server",454,200);Option(p,"Вернуть IP","server-back",674,208);
  p=pages[2];L(p,"Правила и состояние маршрутов",22,22,850,42,ink,16,true);
  L(p,"Сначала проверьте черновик. Применение и откат могут прервать соединение.\nДля удаления отдельных правил откройте меню в терминале.",22,72,864,71,muted,11);
  string[] ops={"status","list","check","apply","rollback","menu"}, titles={"Статус","Список","Проверить","Применить","Откат","Меню SSH"};
  for(int j=0;j<6;j++)Option(p,titles[j],ops[j],22+145*j,134);
  L(this,"КОМАНДА НА РОУТЕРЕ",29,420,460,24,mint,10,true);
  preview=new TextBox{ReadOnly=true,BackColor=bg,BorderStyle=BorderStyle.None,ForeColor=ink,Font=new Font("Consolas",12)};
  Put(this,preview,31,453,900,31);
  hint=L(this,"",29,491,902,58,muted,11);
  copy=B(this,"Копировать команду",28,563,245,delegate{try{Clipboard.SetText(Command());}catch(Exception ex){Error(ex.Message);}});
  B(this,"Инструкция",291,563,196,delegate{try{Process.Start("https://github.com/d0602821-star/podkop-ports#readme");}catch(Exception ex){Error(ex.Message);}});
  run=B(this,"Открыть в SSH",652,563,280,Launch,true);Page(0);
 }
 static string IP(string value){
  IPAddress ip;
  if(!Regex.IsMatch(value,@"\A[0-9]{1,3}(\.[0-9]{1,3}){3}\z")||!IPAddress.TryParse(value,out ip)||ip.ToString()!=value)throw new Exception("Укажите IPv4 в формате 192.168.1.100.");
  return value;
 }
 static string Port(string value){
  if(!Regex.IsMatch(value,@"\A[1-9][0-9]{0,4}\z")||int.Parse(value)>65535)throw new Exception("Порт должен быть от 1 до 65535.");
  return value;
 }
 string Command(){
  string cmd="podkop-ports "+action;
  if(action=="test"||action=="add"||action=="server"||action=="server-test"){
   if(!Regex.IsMatch(section.Text,@"\A[A-Za-z0-9_]{1,128}\z"))throw new Exception("В имени секции допустимы латинские буквы, цифры и знак подчёркивания.");
   if(action.StartsWith("server"))return cmd+" "+section.Text+" "+IP(host.Text);
   return cmd+" "+IP(pc.Text)+(protocol.SelectedIndex==0?" udp":" tcp")+(side.SelectedIndex==0?" src ":" dst ")+Port(number.Text)+" "+section.Text;
  }
  return cmd;
 }
 bool Restart(){return action=="apply"||action=="rollback"||action=="server"||action=="server-back";}
 void RefreshCommand(){
  if(run==null)return;
  copy.Enabled=run.Enabled=false;preview.Text="";
  try{
   preview.Text=Command();copy.Enabled=true;IP(router.Text);Port(port.Text);run.Enabled=true;
   hint.Text=Restart()?"Возможен перезапуск Podkop. Выйдите из игры и следуйте подсказкам терминала.":action=="add"?"Сохранится только черновик. Для применения откройте «Управление».":action=="menu"?"Откроется интерактивное меню. Выбранные в нём операции могут изменить маршруты.":"Результат появится в терминале SSH. На роутере должен быть установлен podkop-ports.";
  }catch(Exception e){hint.Text=e.Message;}
 }
 void Error(string s){MessageBox.Show(this,s,"Podkop Ports",MessageBoxButtons.OK,MessageBoxIcon.Warning);}
 void Launch(){
  try{
   string target="root@"+IP(router.Text), cmd=Command(), sshPort=Port(port.Text);
   if(MessageBox.Show(this,target+" : "+sshPort+"\n\n"+cmd+"\n\n"+hint.Text+"\n\nПродолжить?","Подключение SSH",MessageBoxButtons.YesNo,MessageBoxIcon.Question,MessageBoxDefaultButton.Button2)!=DialogResult.Yes)return;
   string ssh=Path.Combine(Environment.SystemDirectory,"OpenSSH","ssh.exe");
   if(!File.Exists(ssh))throw new Exception("Установите компонент Windows «Клиент OpenSSH» или скопируйте команду в свой SSH-терминал.");
   string remote=cmd+"; rc=$?; echo; echo Exit: $rc; echo Press Enter; read done; exit $rc";
   Process.Start(new ProcessStartInfo(ssh,"-t -p "+sshPort+" "+target+" \""+remote+"\""){UseShellExecute=true});
  }catch(Exception e){Error(e.Message);}
 }
 static void Check(bool ok){if(!ok)throw new Exception("Offline check failed");}
 void Test(){
  Check(!run.Enabled);pc.Text="192.0.2.100";Check(Command()=="podkop-ports test 192.0.2.100 udp src 3074 gaming_proxy");
  protocol.SelectedIndex=1;side.SelectedIndex=1;SelectAction(pages[0],"add");Check(Command()=="podkop-ports add 192.0.2.100 tcp dst 3074 gaming_proxy");
  foreach(string value in new[]{"0","65536","22;id","-1",""}){number.Text=value;Check(!run.Enabled&&!copy.Enabled);}
  number.Text="3074";protocol.SelectedIndex=side.SelectedIndex=0;
  section.Text="bad name";Check(!run.Enabled);section.Text="gaming_proxy";
  router.Text="999.1.2.3";Check(!run.Enabled);router.Text="192.0.2.1";
  Page(1);SelectAction(pages[1],"server-test");Check(!run.Enabled);host.Text="203.0.113.10";Check(Command()=="podkop-ports server-test gaming_proxy 203.0.113.10");
  Opacity=0;ShowInTaskbar=false;Show();Directory.CreateDirectory("screenshots");
  for(int i=0;i<3;i++){
   Page(i);if(i==1)SelectAction(pages[i],"server-test");
   Check(run.Enabled);Application.DoEvents();
   using(var b=new Bitmap(Width,Height)){DrawToBitmap(b,new Rectangle(Point.Empty,Size));b.Save("screenshots/"+new[]{"Rule","Server","Manage"}[i]+".png",System.Drawing.Imaging.ImageFormat.Png);}
  }
 }
 [STAThread] static int Main(string[] args){
  Application.EnableVisualStyles();Application.SetCompatibleTextRenderingDefault(false);
  using(var app=new Ports()){
   if(args.Length==0)Application.Run(app);
   else if(args[0]=="--self-test"){try{app.Test();}catch{return 1;}}
   else return 2;
  }
  return 0;
 }
}
