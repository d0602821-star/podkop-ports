using System;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Windows.Forms;

class RaisedButton : Button {
    bool hover, held, space;
    public RaisedButton() { DoubleBuffered = true; }
    protected override void OnMouseEnter(EventArgs e) { base.OnMouseEnter(e); hover=true; Invalidate(); }
    protected override void OnMouseLeave(EventArgs e) { base.OnMouseLeave(e); hover=false; Invalidate(); }
    protected override void OnMouseDown(MouseEventArgs e) { base.OnMouseDown(e); held=e.Button==MouseButtons.Left; Invalidate(); }
    protected override void OnMouseUp(MouseEventArgs e) { held=false; base.OnMouseUp(e); Invalidate(); }
    protected override void OnMouseCaptureChanged(EventArgs e) { if(!Capture) held=false; base.OnMouseCaptureChanged(e); Invalidate(); }
    protected override void OnKeyDown(KeyEventArgs e) { if(e.KeyCode==Keys.Space) space=true; base.OnKeyDown(e); Invalidate(); }
    protected override void OnKeyUp(KeyEventArgs e) { if(e.KeyCode==Keys.Space) space=false; base.OnKeyUp(e); Invalidate(); }
    protected override void OnLostFocus(EventArgs e) { space=false; base.OnLostFocus(e); Invalidate(); }
    static GraphicsPath Shape(Rectangle r) {
        var p=new GraphicsPath();
        p.AddArc(r.Left,r.Top,14,14,180,90);
        p.AddArc(r.Right-14,r.Top,14,14,270,90);
        p.AddArc(r.Right-14,r.Bottom-14,14,14,0,90);
        p.AddArc(r.Left,r.Bottom-14,14,14,90,90);
        p.CloseFigure();
        return p;
    }
    protected override void OnPaint(PaintEventArgs e) {
        if(Width<20||Height<20){base.OnPaint(e);return;}
        Graphics g=e.Graphics;
        g.Clear(Parent==null?BackColor:Parent.BackColor);
        g.SmoothingMode=SmoothingMode.AntiAlias;
        bool down=Enabled&&(space||held&&ClientRectangle.Contains(PointToClient(MousePosition)));
        bool active=BackColor.B>120;
        Color top=active?Color.FromArgb(47,133,215):Color.FromArgb(49,71,100);
        Color bottom=active?Color.FromArgb(22,81,151):Color.FromArgb(25,41,64);
        if(BackColor.R>120 && BackColor.R>BackColor.B){top=Color.FromArgb(191,69,105);bottom=Color.FromArgb(124,33,65);active=true;}
        if(!Enabled){top=Color.FromArgb(36,49,68);bottom=Color.FromArgb(28,39,56);}
        else if(down){Color tmp=bottom;bottom=top;top=tmp;}
        else if(hover){top=ControlPaint.Light(top,.18f);bottom=ControlPaint.Light(bottom,.1f);}
        var r=new Rectangle(1,1,Width-3,Height-6);
        using(var shadow=Shape(new Rectangle(1,4,r.Width,r.Height)))
        using(var brush=new SolidBrush(active?Color.FromArgb(9,43,89):Color.FromArgb(6,13,24)))
            g.FillPath(brush,shadow);
        if(down)r.Offset(0,2);
        using(var face=Shape(r))
        using(var fill=new LinearGradientBrush(r,top,bottom,90f))
        using(var edge=new Pen(Enabled&&hover?Color.FromArgb(124,205,252):Color.FromArgb(active?115:50,Color.White)))
        using(var light=new Pen(Color.FromArgb(Enabled&&!down?48:12,Color.White))){
            g.FillPath(fill,face);g.DrawPath(edge,face);
            g.DrawLine(light,9,r.Top+1,r.Right-8,r.Top+1);
        }
        if(Focused&&ShowFocusCues) ControlPaint.DrawFocusRectangle(g,Rectangle.Inflate(r,-4,-4),Color.White,bottom);
        var align=TextAlign==ContentAlignment.MiddleLeft?TextFormatFlags.Left:TextFormatFlags.HorizontalCenter;
        TextRenderer.DrawText(g,Text,Font,r,Enabled?ForeColor:Color.FromArgb(148,164,185),
            align|TextFormatFlags.VerticalCenter|TextFormatFlags.SingleLine|TextFormatFlags.EndEllipsis|TextFormatFlags.NoPrefix);
    }
}
