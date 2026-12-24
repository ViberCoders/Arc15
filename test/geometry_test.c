#include "../tweak/A15Geometry.h"
#include <stdio.h>
#include <assert.h>
int main(void){
  for(int side=320;side<=430;side+=55) for(int n=1;n<=13;n++) for(int b=0;b<2;b++){
    A15Layout l=A15MakeLayout(n,side); double px=0,py=0;
    for(int i=0;i<n;i++){ double x,y; A15Center(l,i,b,1,&x,&y);
      assert(A15HitIndex(l,x,y,b)==i);                       // pointing at a button selects it
      assert(x+l.size/2<=side && y+l.size/2<=side);         // stays on screen
      assert(x-l.size/2>=-1 && y-l.size/2>=-1);
      if(i) assert(hypot(x-px,y-py)>=l.size-1);             // no overlap
      if(i) assert(b ? y<py : y>py);                        // list order runs top to bottom
      px=x;py=y; }
    assert(A15HitIndex(l,10,10,b)==-1);
    if(side==320&&b) printf("n=%d radius=%.0f size=%.0f\n",n,l.radius,l.size);
  }
  // The arc must keep pace with the finger: about 2.9pt of growth per point moved at the default setting.
  for(int n=1;n<=13;n++){ A15Layout l=A15MakeLayout(n,320); double pace=l.radius/A15Travel(l,60); assert(pace>2.9&&pace<2.93); }
  for(int w=320;w<=932;w+=4) for(double s=1;s<=5;s+=.5){ double r=A15CornerReach(s,w);   // never reaches the middle
    assert(r>=20&&r<w*.45); assert(s==1||r>=A15CornerReach(s-.5,w)); }
  puts("all layouts ok"); }
