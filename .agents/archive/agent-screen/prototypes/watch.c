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
static void re(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t a,uint32_t c,uint32_t n){ready=1;}
static void fa(void*d,struct zwlr_screencopy_frame_v1*f){fail=1;}
static void da(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t x,uint32_t y,uint32_t w,uint32_t h){}
static void dm(void*d,struct zwlr_screencopy_frame_v1*f,uint32_t a,uint32_t w,uint32_t h){}
static void bd(void*d,struct zwlr_screencopy_frame_v1*f){if(!b){int fd=memfd_create("f",0);ftruncate(fd,S*H);struct wl_shm_pool*p=wl_shm_create_pool(shm,fd,S*H);b=wl_shm_pool_create_buffer(p,0,W,H,S,F);}zwlr_screencopy_frame_v1_copy_with_damage(f,b);}
static const struct zwlr_screencopy_frame_v1_listener fli={bu,fl,re,fa,da,dm,bd};
int main(){struct wl_display*d=wl_display_connect(0);struct wl_registry*r=wl_display_get_registry(d);wl_registry_add_listener(r,&l,0);wl_display_roundtrip(d);int n=0,last=-1;struct timespec s,e;clock_gettime(CLOCK_MONOTONIC,&s);
for(;;){ready=fail=0;struct zwlr_screencopy_frame_v1*f=zwlr_screencopy_manager_v1_capture_output(m,1,o);zwlr_screencopy_frame_v1_add_listener(f,&fli,0);while(!ready&&!fail)if(wl_display_dispatch(d)<0)return 0;zwlr_screencopy_frame_v1_destroy(f);if(fail){puts("R fail");return 1;}n++;clock_gettime(CLOCK_MONOTONIC,&e);printf("F %ld\n",(e.tv_sec-s.tv_sec)*1000+(e.tv_nsec-s.tv_nsec)/1000000);fflush(stdout);}}
