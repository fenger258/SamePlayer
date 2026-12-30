//
//  PXFM-Bridging-Header.h
//  FFmpeg C 接口暴露给 Swift：只用于解封装与解析，视频解码走 VideoToolbox。
//

#import <libavformat/avformat.h>
#import <libavcodec/avcodec.h>
#import <libavutil/avutil.h>
#import <libavutil/opt.h>
#import <libavutil/imgutils.h>
#import <libavutil/channel_layout.h>
#import <libavutil/samplefmt.h>
#import <libswresample/swresample.h>
#import <libavutil/error.h>
