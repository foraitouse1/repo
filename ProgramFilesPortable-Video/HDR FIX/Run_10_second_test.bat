::10 second test
::ffmpeg.exe -init_hw_device vulkan -ss 00:01:00 -t 15 -i "C:\Temp\3-01 Hegemony, Part II.mp4" -vf "libplacebo=apply_dolbyvision=true:tonemapping=bt.2390:colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:format=yuv420p" -c:v libx264 -crf 18 -c:a copy "test_clip.mp4"

ffmpeg.exe -init_hw_device vulkan -i "C:\Temp\3-01 Hegemony, Part II.mp4" -vf "libplacebo=apply_dolbyvision=true:tonemapping=bt.2390:colorspace=bt709:color_primaries=bt709:color_trc=bt709:range=tv:format=yuv420p" -c:v libx264 -crf 18 -c:a copy "3-01 Hegemony, Part II.mp4"