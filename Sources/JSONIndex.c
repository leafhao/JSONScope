#include "JSONIndex.h"
#include <stdlib.h>
#include <string.h>
#include <limits.h>

typedef struct { const uint8_t *s; size_t n,p; JSToken *t; uint32_t count,capacity; const char *error; size_t error_pos; } Parser;
static int fail(Parser *p,const char *msg) { if(!p->error){p->error=msg;p->error_pos=p->p;}return 0; }
static void ws(Parser *p){while(p->p<p->n && (p->s[p->p]==32||p->s[p->p]==9||p->s[p->p]==10||p->s[p->p]==13))p->p++;}
static uint32_t add(Parser *p,uint32_t kind,uint32_t parent,uint32_t key){
    if(p->count==p->capacity){
        if(p->capacity>UINT32_MAX/2){fail(p,"Too many JSON values");return UINT32_MAX;}
        uint32_t cap=p->capacity?p->capacity*2:1024;
        JSToken *t=realloc(p->t,(size_t)cap*sizeof(JSToken));
        if(!t){fail(p,"Not enough memory for JSON index");return UINT32_MAX;}
        p->t=t;p->capacity=cap;
    }
    uint32_t i=p->count++;p->t[i]=(JSToken){.start=p->p,.parent=parent,.key=key,.kind=kind};return i;
}
static int hex(uint8_t c){return(c>='0'&&c<='9')||(c>='a'&&c<='f')||(c>='A'&&c<='F');}
static int str(Parser *p,uint32_t parent,uint32_t key,uint32_t *out){
    uint32_t i=add(p,J_STRING,parent,key);if(i==UINT32_MAX)return 0;*out=i;p->p++;
    while(p->p<p->n){
        uint8_t c=p->s[p->p++];
        if(c=='"'){p->t[i].end=p->p;p->t[i].next=p->count;return 1;}
        if(c<32)return fail(p,"Unescaped control character in string");
        if(c=='\\'){
            if(p->p>=p->n)return fail(p,"Incomplete string escape");
            c=p->s[p->p++];
            if(c=='u'){for(int k=0;k<4;k++){if(p->p>=p->n||!hex(p->s[p->p]))return fail(p,"Invalid Unicode escape");p->p++;}}
            else if(!c || !strchr("\"\\/bfnrt",c))return fail(p,"Invalid string escape");
        }else if(c>=128){
            int extra;uint32_t value,min;
            if(c>=0xC2&&c<=0xDF){extra=1;value=c&31;min=128;}
            else if(c>=0xE0&&c<=0xEF){extra=2;value=c&15;min=2048;}
            else if(c>=0xF0&&c<=0xF4){extra=3;value=c&7;min=65536;}
            else return fail(p,"Invalid UTF-8 in string");
            for(int k=0;k<extra;k++){if(p->p>=p->n||(p->s[p->p]&0xC0)!=0x80)return fail(p,"Invalid UTF-8 continuation");value=(value<<6)|(p->s[p->p++]&63);}
            if(value<min||value>0x10FFFF||(value>=0xD800&&value<=0xDFFF))return fail(p,"Invalid UTF-8 code point");
        }
    }return fail(p,"Unterminated string");
}
static int value(Parser*,uint32_t,uint32_t,int,uint32_t*);
static int container(Parser *p,uint32_t parent,uint32_t key,int depth,uint32_t *out){
    int object=p->s[p->p]=='{';uint8_t end=object?'}':']';
    uint32_t i=add(p,object?J_OBJECT:J_ARRAY,parent,key);if(i==UINT32_MAX)return 0;*out=i;p->p++;ws(p);
    if(p->p<p->n&&p->s[p->p]==end){p->p++;goto done;}
    for(;;){
        uint32_t k=UINT32_MAX,v;
        if(object){
            if(p->p>=p->n||p->s[p->p]!='"')return fail(p,"Expected an object key");
            if(!str(p,i,UINT32_MAX,&k))return 0;ws(p);
            if(p->p>=p->n||p->s[p->p++]!=':')return fail(p,"Expected ':' after object key");ws(p);
        }
        if(!value(p,i,k,depth+1,&v))return 0;
        p->t[v].ordinal=p->t[i].count++;
        ws(p);
        if(p->p>=p->n)return fail(p,"Unterminated object or array");
        if(p->s[p->p]==end){p->p++;break;}
        if(p->s[p->p++]!=',')return fail(p,"Expected ',' between values");ws(p);
    }
done:p->t[i].end=p->p;p->t[i].next=p->count;return 1;
}
static int value(Parser *p,uint32_t parent,uint32_t key,int depth,uint32_t *out){
    if(depth>512)return fail(p,"JSON nesting exceeds 512 levels");
    ws(p);if(p->p>=p->n)return fail(p,"Expected a JSON value");uint8_t c=p->s[p->p];
    if(c=='{'||c=='[')return container(p,parent,key,depth,out);
    if(c=='"')return str(p,parent,key,out);
    uint32_t kind=J_NUMBER;const char *literal=NULL;
    if(c=='t'){literal="true";kind=J_BOOL;}else if(c=='f'){literal="false";kind=J_BOOL;}else if(c=='n'){literal="null";kind=J_NULL;}
    uint32_t i=add(p,kind,parent,key);if(i==UINT32_MAX)return 0;*out=i;
    if(literal){size_t len=strlen(literal);if(p->n-p->p<len||memcmp(p->s+p->p,literal,len))return fail(p,"Invalid JSON literal");p->p+=len;}
    else{
        if(c=='-')p->p++;
        if(p->p>=p->n)return fail(p,"Incomplete number");
        c=p->s[p->p];
        if(c=='0')p->p++;
        else if(c>='1'&&c<='9'){do{p->p++;}while(p->p<p->n&&p->s[p->p]>='0'&&p->s[p->p]<='9');}
        else return fail(p,"Invalid JSON value");
        if(p->p<p->n&&p->s[p->p]=='.'){p->p++;size_t begin=p->p;while(p->p<p->n&&p->s[p->p]>='0'&&p->s[p->p]<='9')p->p++;if(begin==p->p)return fail(p,"Expected digits after decimal point");}
        if(p->p<p->n&&(p->s[p->p]=='e'||p->s[p->p]=='E')){p->p++;if(p->p<p->n&&(p->s[p->p]=='+'||p->s[p->p]=='-'))p->p++;size_t begin=p->p;while(p->p<p->n&&p->s[p->p]>='0'&&p->s[p->p]<='9')p->p++;if(begin==p->p)return fail(p,"Expected exponent digits");}
    }
    p->t[i].end=p->p;p->t[i].next=p->count;return 1;
}
JSIndex js_index(const uint8_t *s,size_t n){
    Parser p={.s=s,.n=n};uint32_t root;
    if(n>=3&&s[0]==0xEF&&s[1]==0xBB&&s[2]==0xBF)p.p=3;
    int ok=value(&p,UINT32_MAX,UINT32_MAX,0,&root);ws(&p);
    if(ok&&p.p!=n)fail(&p,"Unexpected content after JSON value");
    if(p.error){free(p.t);return(JSIndex){.error=p.error,.error_offset=p.error_pos};}
    if(p.count && p.capacity > p.count*2){
        JSToken *compact=realloc(p.t,(size_t)p.count*sizeof(JSToken));
        if(compact)p.t=compact;
    }
    return(JSIndex){.tokens=p.t,.count=p.count};
}
void js_free(JSIndex index){free(index.tokens);}
