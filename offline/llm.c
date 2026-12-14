/* Experimental Llama 2 q8 worker. Includes pinned upstream implementation at build time. */
#define TESTING
#include "runq.c"
#include <sys/resource.h>
#include <sys/stat.h>

static int validate_model(const char *path, Config *p, int *group){
    FILE *f=fopen(path,"rb");if(!f)return 0;
    uint32_t magic=0,version=0;uint8_t shared=0;
    int ok=fread(&magic,4,1,f)==1&&fread(&version,4,1,f)==1&&fread(p,sizeof *p,1,f)==1&&fread(&shared,1,1,f)==1&&fread(group,4,1,f)==1;
    struct stat st;ok=ok&&fstat(fileno(f),&st)==0;fclose(f);
    if(!ok||magic!=0x616b3432||version!=2||shared>1||p->dim<32||p->dim>512||p->hidden_dim<32||p->hidden_dim>2048||p->n_layers<1||p->n_layers>12||p->n_heads<1||p->n_heads>16||p->n_kv_heads<1||p->n_kv_heads>p->n_heads||p->n_heads%p->n_kv_heads||p->dim%p->n_heads||(p->dim/p->n_heads)%2||p->vocab_size<259||p->vocab_size>32000||p->seq_len<64||p->seq_len>4096||*group<1||*group>128||p->dim%*group||p->hidden_dim%*group)return 0;
    uint64_t d=p->dim,h=p->hidden_dim,l=p->n_layers,v=p->vocab_size,kv=d*p->n_kv_heads/p->n_heads;
    if(kv%*group)return 0;
    uint64_t q=v*d*(shared?1:2)+l*(2*d*d+2*d*kv+3*d*h);
    uint64_t size=256+4*(2*l*d+d)+q+4*q/ *group;
    return size==(uint64_t)st.st_size && size<=48*1024*1024 && 4*v*d<=48*1024*1024;
}
static int validate_tokenizer(const char *path,int vocab){
    FILE *f=fopen(path,"rb");if(!f)return 0;
    int max=0,len=0;float score;
    int ok=fread(&max,4,1,f)==1&&max>=1&&max<=512;
    char buf[512];
    for(int i=0;ok&&i<vocab;i++){
        ok=fread(&score,4,1,f)==1&&fread(&len,4,1,f)==1&&len>0&&len<=max&&fread(buf,1,len,f)==(size_t)len&&!memchr(buf,0,len);
    }
    ok=ok&&fgetc(f)==EOF;fclose(f);return ok;
}
int sa_llm_generate(const char *input,const char *output,const char *model,const char *tokenizer,int cap,int (*cancelled)(void *),void *opaque){
    if(cap!=128&&cap!=256)return 2;
    Config cfg;int group;
    if(!validate_model(model,&cfg,&group)||!validate_tokenizer(tokenizer,cfg.vocab_size))return 3;
    char question[513]={0};FILE *in=fopen(input,"rb");if(!in)return 3;
    size_t n=fread(question,1,512,in);int extra=fgetc(in);fclose(in);
    if(!n||extra!=EOF||memchr(question,0,n))return 3;
    char prompt[600];snprintf(prompt,sizeof prompt,"Question: %s\nAnswer:",question);
    Transformer t={0};
    read_checkpoint((char *)model,&t.config,&t.weights,&t.fd,&t.data,&t.file_size);
    if(t.config.seq_len>cap)t.config.seq_len=cap;
    malloc_run_state(&t.state,&t.config);
    Tokenizer tok={0};build_tokenizer(&tok,(char *)tokenizer,t.config.vocab_size);
    int tokens[604],count=0;encode(&tok,prompt,1,0,tokens,&count);
    int rc=4;
    if(count>0&&count<t.config.seq_len-4){
        FILE *out=fopen(output,"wb");
        if(out){
            int next=0,token=0,generated=0;size_t total=0;
            for(int pos=0;pos<t.config.seq_len&&generated<60;pos++){
                if(cancelled&&cancelled(opaque))break;
                token=pos<count?tokens[pos]:next;
                if(token<0||token>=t.config.vocab_size)break;
                float *logits=forward(&t,token,pos);
                next=sample_argmax(logits,t.config.vocab_size);
                if(pos>=count-1){
                    if(next==1||next==2)break;
                    char *piece=decode(&tok,token,next);
                    size_t len=strlen(piece);if(total+len>1024)break;
                    if(len==1&&(unsigned char)piece[0]<32&&piece[0]!='\n'&&piece[0]!='\t')continue;
                    if(fwrite(piece,1,len,out)!=len)break;
                    total+=len;generated++;
                }
            }
            rc=total&&!(cancelled&&cancelled(opaque))?0:4;if(fclose(out))rc=4;
        }
    }
    free_tokenizer(&tok);free_transformer(&t);return rc;
}

#ifndef SA_EMBEDDED
int main(int argc,char **argv){
    if(argc!=6)return 2;
    struct rlimit maxfile={8192,8192};setrlimit(RLIMIT_FSIZE,&maxfile);
    return sa_llm_generate(argv[1],argv[2],argv[3],argv[4],atoi(argv[5]),NULL,NULL);
}
#endif
