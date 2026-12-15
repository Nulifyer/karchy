// ptr <screenw> <screenh> <x> <y> [click] : absolute move, optional left click
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>
#include <wayland-client.h>
#include "vp.h"
static struct zwlr_virtual_pointer_manager_v1 *m; static struct wl_seat *seat; static int seats;
static void g(void*d,struct wl_registry*r,uint32_t n,const char*i,uint32_t v){
 if(!strcmp(i,"zwlr_virtual_pointer_manager_v1"))m=wl_registry_bind(r,n,&zwlr_virtual_pointer_manager_v1_interface,1);
 if(!strcmp(i,"wl_seat")){seats++;if(!seat)seat=wl_registry_bind(r,n,&wl_seat_interface,1);}}
static void gr(void*d,struct wl_registry*r,uint32_t n){}
static const struct wl_registry_listener l={g,gr};
static uint32_t t(){struct timespec s;clock_gettime(CLOCK_MONOTONIC,&s);return s.tv_sec*1000+s.tv_nsec/1000000;}
int main(int c,char**a){struct wl_display*d=wl_display_connect(0);if(!d)return 1;struct wl_registry*r=wl_display_get_registry(d);
 wl_registry_add_listener(r,&l,0);wl_display_roundtrip(d);if(!m){puts("no virtual pointer");return 2;}
 struct zwlr_virtual_pointer_v1*p=zwlr_virtual_pointer_manager_v1_create_virtual_pointer(m,seat);
 zwlr_virtual_pointer_v1_motion_absolute(p,t(),atoi(a[3]),atoi(a[4]),atoi(a[1]),atoi(a[2]));zwlr_virtual_pointer_v1_frame(p);wl_display_roundtrip(d);usleep(150000);
 int n=getenv("NUDGE")?atoi(getenv("NUDGE")):0;for(int i=1;i<=n;i++){zwlr_virtual_pointer_v1_motion_absolute(p,t(),atoi(a[3])+i%3,atoi(a[4])+i%2,atoi(a[1]),atoi(a[2]));zwlr_virtual_pointer_v1_frame(p);wl_display_roundtrip(d);usleep(30000);}
 if(c>5)for(int s=1;s>=0;s--){zwlr_virtual_pointer_v1_button(p,t(),0x110,s);zwlr_virtual_pointer_v1_frame(p);wl_display_roundtrip(d);usleep(60000);}
 usleep(300000);printf("ok seats=%d\n",seats);return 0;}
