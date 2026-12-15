#define _GNU_SOURCE
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <time.h>
#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>
#include "sc.h"
static struct zwlr_screencopy_manager_v1*m;static struct wl_output*o;static struct wl_shm*shm;static struct wl_buffer*b;static int ready,fail;static uint32_t F,W,H,S;
static void g(void*d,struct wl_registry*r,uint32_t n,const char*i,uint32_t v){if(!strcmp(i,"zwlr_screencopy_manager_v1"))m=wl_registry_bind(r,n,&zwlr_screencopy_manager_v1_interface,3);if(!strcmp(i,"wl_output")&&!o)o=wl_registry_bind(r,n,&wl_output_interface,1);if(!strcmp(i,"wl_shm"))shm=wl_registry_bind(r,n,&wl_shm_interface,1);}
static void gr(void*d,struct wl_registry*r,uint32_t n){}
static const struct wl_registry_listener l={g,gr};
static void bu(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t a,uint32_t w,uint32_t h,uint32_t s){F=a;W=w;H=h;S=s;}
static void fl(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t x){}
static long long TS;static void re(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t a,uint32_t c,uint32_t n){TS=(((long long)a<<32)|c)*1000000LL+n/1000;ready=1;}
static void fa(void*d,struct zwlr_screencopy_frame_v1*f){fail=1;}
static void da(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t x,uint32_t y,uint32_t w,uint32_t h){}
static void dm(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t a,uint32_t w,uint32_t h){}
static int MF;static void bd(void*d,struct zwlr_screencopy_frame_v1*f){if(!b){int fd=MF=memfd_create("f",0);ftruncate(fd,S*H);struct wl_shm_pool*p=wl_shm_create_pool(shm,fd,S*H);b=wl_shm_pool_create_buffer(p,0,W,H,S,F);}zwlr_screencopy_frame_v1_copy_with_damage(f,b);}
static const struct zwlr_screencopy_frame_v1_listener fli={bu,fl,re,fa,da,dm,bd};

#include <poll.h>
typedef struct{int x0,y0,x1,y1;long long t;long px;uint8_t*d;}Fr; static Fr fr[2000];static int n; static size_t mem;
static long diff(uint32_t*a,uint32_t*b,int*r){long c=0;r[0]=W;r[1]=H;r[2]=r[3]=0;for(uint32_t y=0;y<H;y++){if(!memcmp(a+y*W,b+y*W,W*4))continue;for(uint32_t x=0;x<W;x++){uint32_t p=a[y*W+x],q=b[y*W+x];int e=abs((int)(p&255)-(int)(q&255))+abs((int)(p>>8&255)-(int)(q>>8&255))+abs((int)(p>>16&255)-(int)(q>>16&255));if(e>24){c++;if((int)x<r[0])r[0]=x;if((int)x>=r[2])r[2]=x+1;if((int)y<r[1])r[1]=y;if((int)y>=r[3])r[3]=y+1;}}}return c;}
static uint32_t*full(int i){return (uint32_t*)fr[i].d;}
static void ppm(const char*dir,int i,const char*tag){char p[512];snprintf(p,512,"%s/%03d-%s.ppm",dir,i,tag);FILE*f=fopen(p,"wb");fprintf(f,"P6 %d %d 255\n",W,H);uint32_t*q=full(i);uint8_t*o=malloc(W*H*3);for(uint32_t k=0;k<W*H;k++){o[k*3]=q[k]>>16;o[k*3+1]=q[k]>>8;o[k*3+2]=q[k];}fwrite(o,3,W*H,f);fclose(f);free(o);}
static double left(int*p,int*w){long wd=0;*w=0;for(int i=0;i<n;i++)if(!p[i]){long best=1L<<60;int r4[4];for(int j=0;j<n;j++)if(p[j]){long q=diff(full(i),full(j),r4);if(q<best)best=q;}if(best>wd){wd=best;*w=i;}}return 100.0*wd/(W*H);}
int main(int c,char**a){double secs=atof(a[1]);const char*dir=a[2];int N=atoi(a[3]);struct wl_display*d=wl_display_connect(0);struct wl_registry*r=wl_display_get_registry(d);wl_registry_add_listener(r,&l,0);wl_display_roundtrip(d);struct timespec s,e;clock_gettime(CLOCK_MONOTONIC,&s);long long end=s.tv_sec*1000000LL+s.tv_nsec/1000+(long long)(secs*1e6);uint32_t*map=0;
for(;;){ready=fail=0;struct zwlr_screencopy_frame_v1*f=zwlr_screencopy_manager_v1_capture_output(m,0,o);zwlr_screencopy_frame_v1_add_listener(f,&fli,0);int out=0;while(!ready&&!fail){wl_display_flush(d);struct pollfd p={wl_display_get_fd(d),POLLIN,0};clock_gettime(CLOCK_MONOTONIC,&e);long long now=e.tv_sec*1000000LL+e.tv_nsec/1000;if(now>=end||!poll(&p,1,(end-now)/1000+1)){out=1;break;}if(wl_display_dispatch(d)<0)return 1;}if(out||fail)break;zwlr_screencopy_frame_v1_destroy(f);if(!map)map=mmap(0,S*H,PROT_READ,MAP_SHARED,MF,0);
 if(getenv("DECODE")){static int got;static long long tp;int v=0;for(int b=0;b<12;b++)if((map[100*W+40+b*80]&255)>128)v|=1<<b;printf("D %d %lld\n",v,TS/1000);continue;}
 int b4[4];if(n){fr[n].px=diff(full(n-1),map,b4);if(!fr[n].px)continue;fr[n].x0=b4[0];fr[n].y0=b4[1];fr[n].x1=b4[2];fr[n].y1=b4[3];}fr[n].t=TS;fr[n].d=malloc(S*H);memcpy(fr[n].d,map,S*H);mem+=S*H;if(++n>=400){puts("frame limit");break;}}
 if(n<2){puts("nothing changed");return 0;}
 int pick[2000]={0},np=0,fl[2000]={0};int U[4]={W,H,0,0};double cum[2000]={0};long long t0=fr[1].t;
 for(int i=1;i<n;i++){cum[i]=cum[i-1]+fr[i].px;if(fr[i].x0<U[0])U[0]=fr[i].x0;if(fr[i].y0<U[1])U[1]=fr[i].y0;if(fr[i].x1>U[2])U[2]=fr[i].x1;if(fr[i].y1>U[3])U[3]=fr[i].y1;}
 printf("frames %d, change lasted %lld ms, area %dx%d at %d,%d\n",n-1,(fr[n-1].t-t0)/1000,U[2]-U[0],U[3]-U[1],U[0],U[1]);
 /* a flash: pixels that leave their value and return to it within 100 ms */
 for(int i=1;i<n-1;i++){for(int k=i+1;k<n&&fr[k].t-fr[i].t<=100000;k++){uint32_t*A=full(i-1),*B=full(i),*C=full(k);long back=0,all=0;int bx[4]={W,H,0,0};for(int y=fr[i].y0;y<fr[i].y1;y++)for(int x=fr[i].x0;x<fr[i].x1;x++){uint32_t p=A[y*W+x],q=B[y*W+x],z=C[y*W+x];int e1=abs((int)(p>>8&255)-(int)(q>>8&255)),e2=abs((int)(p>>8&255)-(int)(z>>8&255));if(e1>8)all++;if(e1>8&&e2<8){back++;if(x<bx[0])bx[0]=x;if(x>=bx[2])bx[2]=x+1;if(y<bx[1])bx[1]=y;if(y>=bx[3])bx[3]=y+1;}}
  if(back>60&&back>all*0.6){fl[i]=1;printf("flicker at %lld ms for %lld ms: %ld pixels changed and changed back, area %dx%d at %d,%d\n",(fr[i].t-t0)/1000,(fr[k].t-fr[i].t)/1000,back,bx[2]-bx[0],bx[3]-bx[1],bx[0],bx[1]);break;}}}
 long long gap=0,gt=0;for(int i=2;i<n;i++)if(fr[i].t-fr[i-1].t>gap){gap=fr[i].t-fr[i-1].t;gt=fr[i-1].t;}printf("longest pause %lld ms, at %lld ms\n",gap/1000,(gt-t0)/1000);
 pick[0]=pick[n-1]=1;np=2;for(int i=1;i<n&&np<N-1;i++)if(fl[i]){if(!pick[i]){pick[i]=1;np++;}}
 {int old[2000],w;memcpy(old,pick,sizeof old);int want=N-np;for(int q=1;q<=want;q++){double t=cum[n-1]*q/(want+1);int i=1;while(i<n-1&&cum[i]<t)i++;while(i<n-1&&old[i])i++;old[i]=1;}double z=left(old,&w);printf("OLD leaves out %.2f%% at %lld ms\n",z,(fr[w].t-t0)/1000);
 /* new: at most 3 flickers, then the frame least like any picked one */ memset(pick,0,sizeof pick);pick[0]=pick[n-1]=1;np=2;for(int k=0;k<3;k++){int b=-1;for(int i=1;i<n;i++)if(fl[i]&&!pick[i]&&(b<0||fr[i].px>fr[b].px))b=i;if(b>0){pick[b]=1;np++;}}
 while(np<N&&np<n){left(pick,&w);if(pick[w]||!w)break;pick[w]=1;np++;}z=left(pick,&w);printf("NEW leaves out %.2f%% at %lld ms\n",z,(fr[w].t-t0)/1000);}
 for(int i=0;i<n;i++)if(pick[i]){char t[40];snprintf(t,40,"%lldms%s",i?(fr[i].t-t0)/1000:-1,fl[i]?"-flicker":"");ppm(dir,i,t);}
 if(getenv("ALL"))for(int i=0;i<n;i++){char t[40];snprintf(t,40,"all-%lld",i?(fr[i].t-t0)/1000:-1);ppm(getenv("ALL"),i,t);}
 {printf("pauses over 500 ms:");for(int i=2;i<n;i++)if(fr[i].t-fr[i-1].t>500000)printf(" %lld..%lld",(fr[i-1].t-t0)/1000,(fr[i].t-t0)/1000);puts("");
 /* worst frame not shown: smallest difference to any picked frame */ long wd=0;int wi=0;for(int i=0;i<n;i++)if(!pick[i]){long best=1L<<60;int r4[4];for(int j=0;j<n;j++)if(pick[j]){long q=diff(full(i),full(j),r4);if(q<best)best=q;}if(best>wd){wd=best;wi=i;}}printf("most different frame left out: %lld ms, %.1f%% of the screen\n",(fr[wi].t-t0)/1000,100.0*wd/(W*H));}
 printf("times");for(int i=1;i<n;i++)printf(" %lld%s",(fr[i].t-t0)/1000,fl[i]?"*":"");printf("\nmemory %zu MB\n",mem>>20);return 0;}
