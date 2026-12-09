/* PocketSphinx 5.0.0 restricted grammar worker, no networking. */
#include <pocketsphinx.h>
#include <stdio.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/resource.h>

int main(int argc,char **argv){
    if(argc!=5)return 2;
    struct rlimit maxfile={8192,8192};setrlimit(RLIMIT_FSIZE,&maxfile);
    char hmm[1024],dict[1024];
    if(snprintf(hmm,sizeof hmm,"%s/en-us",argv[3])>=(int)sizeof hmm ||
       snprintf(dict,sizeof dict,"%s/cmudict-en-us.dict",argv[3])>=(int)sizeof dict)return 2;
    FILE *in=fopen(argv[1],"rb"); if(!in)return 3;
    ps_config_t *cfg=ps_config_init(NULL);
    if(!cfg){fclose(in);return 3;}
    ps_config_set_str(cfg,"hmm",hmm);ps_config_set_str(cfg,"dict",dict);
    ps_config_set_str(cfg,"jsgf",argv[4]);ps_config_set_str(cfg,"lm",NULL);
    ps_config_set_float(cfg,"samprate",16000);ps_config_set_int(cfg,"maxwpf",20);
    if(ps_config_wavfile(cfg,in,argv[1])<0||ps_config_float(cfg,"samprate")!=16000){fclose(in);ps_config_free(cfg);return 4;}
    ps_decoder_t *ps=ps_init(cfg);ps_config_free(cfg);
    if(!ps){fclose(in);return 4;}
    int16_t buf[2048];size_t count=0,n;int ok=ps_start_utt(ps)>=0;
    while(ok&&(n=fread(buf,sizeof *buf,2048,in))>0){
        count+=n;if(count>400000||ps_process_raw(ps,buf,n,0,0)<0)ok=0;
    }
    fclose(in);if(ps_end_utt(ps)<0)ok=0;
    const char *hyp=ok?ps_get_hyp(ps,NULL):NULL;
    int rc=5;
    if(hyp&&*hyp&&count>=1600&&strlen(hyp)<1000){
        FILE *out=fopen(argv[2],"wb");
        if(out){rc=fputs(hyp,out)<0?5:0;if(fclose(out))rc=5;}
    }
    ps_free(ps);return rc;
}
