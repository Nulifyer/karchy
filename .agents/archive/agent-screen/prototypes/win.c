#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <unistd.h>
#include <wayland-client.h>
#include "ft.h"
typedef struct zwlr_foreign_toplevel_handle_v1 H;static struct{H*h,*p;char t[80],a[80];int act,max;}w[32];static int n;static struct wl_seat*seat;static struct zwlr_foreign_toplevel_manager_v1*m;
static int ix(H*h){for(int i=0;i<n;i++)if(w[i].h==h)return i;return -1;}
static void ti(void*d,H*h,const char*s){snprintf(w[ix(h)].t,80,"%s",s);}static void ai(void*d,H*h,const char*s){snprintf(w[ix(h)].a,80,"%s",s);}
static void oe(void*d,H*h,struct wl_output*o){}static void st(void*d,H*h,struct wl_array*a){int i=ix(h);w[i].act=w[i].max=0;uint32_t*s;wl_array_for_each(s,a){if(*s==2)w[i].act=1;if(*s==0)w[i].max=1;}}
static void dn(void*d,H*h){}static void cl(void*d,H*h){}static void pa(void*d,H*h,H*p){w[ix(h)].p=p;}
static const struct zwlr_foreign_toplevel_handle_v1_listener hl={ti,ai,oe,oe,st,dn,cl,pa};
static void tl(void*d,struct zwlr_foreign_toplevel_manager_v1*mm,H*h){w[n++].h=h;zwlr_foreign_toplevel_handle_v1_add_listener(h,&hl,0);}static void fi(void*d,struct zwlr_foreign_toplevel_manager_v1*mm){}
static const struct zwlr_foreign_toplevel_manager_v1_listener ml={tl,fi};
static void g(void*d,struct wl_registry*r,uint32_t k,const char*i,uint32_t v){if(!strcmp(i,"wl_seat"))seat=wl_registry_bind(r,k,&wl_seat_interface,1);if(!strcmp(i,"zwlr_foreign_toplevel_manager_v1")){m=wl_registry_bind(r,k,&zwlr_foreign_toplevel_manager_v1_interface,v<3?v:3);zwlr_foreign_toplevel_manager_v1_add_listener(m,&ml,0);}}
static void gr(void*d,struct wl_registry*r,uint32_t k){}static const struct wl_registry_listener l={g,gr};
int main(int c,char**a){struct wl_display*d=wl_display_connect(0);struct wl_registry*r=wl_display_get_registry(d);wl_registry_add_listener(r,&l,0);for(int i=0;i<4;i++)wl_display_roundtrip(d);
for(int i=0;i<n;i++){if(c==1)printf("R   %s%s | %s%s%s\n",w[i].act?"*":" ",w[i].a,w[i].t,w[i].p?" | child of ":"",w[i].p?w[ix(w[i].p)].t:"");
else if(strstr(w[i].t,a[2])){if(*a[1]=='f')zwlr_foreign_toplevel_handle_v1_activate(w[i].h,seat);if(*a[1]=='m')zwlr_foreign_toplevel_handle_v1_set_maximized(w[i].h);if(*a[1]=='c')zwlr_foreign_toplevel_handle_v1_close(w[i].h);}}
wl_display_roundtrip(d);wl_display_roundtrip(d);return 0;}
