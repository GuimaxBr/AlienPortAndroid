"""Stage only a small bounded PCM footstep subset from the local game."""
import io
import wave

FOOTSTEPS={
    "marine":[f"sound/player/footsteps/concrete{i}.wav" for i in range(1,5)],
    "drone":["sound/aliens/impacts/drone/footstep1a.wav","sound/aliens/impacts/drone/footstep1b.wav"],
}
def valid_pcm(raw):
    if raw is None or not 44<=len(raw)<=512*1024:return False
    try:
        with wave.open(io.BytesIO(raw),"rb") as f:
            n=f.getnframes();rate=f.getframerate();channels=f.getnchannels();width=f.getsampwidth()
            if not (8000<=rate<=48000 and channels in (1,2) and width in (1,2) and 0<n<=rate*2):return False
            return len(f.readframes(n))==n*channels*width
    except (wave.Error,EOFError,ValueError):return False

COMBAT={
    "shot":["sound/weapons/3d/rifle/singleshot.wav"],
    "reload":["sound/weapons/3d/reloads/prifle_a.wav"],
    "attack":["sound/aliens/voc/drone/attack01.wav","sound/aliens/voc/drone/attack02.wav"],
    "death":["sound/aliens/voc/drone/death01.wav"],
}
def stage_audio(destination,read,combat=False):
    dest=destination/"preview_audio";dest.mkdir(exist_ok=True)
    report={}
    for actor,names in ({**FOOTSTEPS,**COMBAT} if combat else FOOTSTEPS).items():
        found=0
        for name in names:
            raw=read(name)
            if not valid_pcm(raw):continue
            (dest/f"{actor}{found}.wav").write_bytes(raw)
            found+=1
        report[actor]=found
    return report
