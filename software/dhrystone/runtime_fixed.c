#include <stddef.h>
static unsigned char heap[128]; static unsigned used;
void *malloc(unsigned n) { unsigned p=(used+3u)&~3u; if(p+n>sizeof(heap)) return 0; used=p+n; return heap+p; }
char *strcpy(char *d,const char *s) { char *r=d; while((*d++=*s++)!=0){} return r; }
int strcmp(const char *a,const char *b) { while(*a && *a==*b){a++;b++;} return (unsigned char)*a-(unsigned char)*b; }
void *memcpy(void *d, const void *s, unsigned n) { unsigned char *o=d; const unsigned char *i=s; while(n--) *o++=*i++; return d; }

long time(long *t) { (void)t; return 0; }

