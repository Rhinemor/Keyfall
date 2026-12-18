// Standalone offline test, using exactly the renderer fed to Windows waveOut.
// c++ -std=c++17 -O2 Windows/tests/audio.cpp -o .build/win/audio-test
// .build/win/audio-test Resources/Banks
// Optional flags: -DKEYFALL_DEMOS plus Windows/midi.cpp renders the sample songs.
// On Windows, -DKEYFALL_DEVICE_TEST -lwinmm also runs a silent real-device test.
#if !defined(_WIN32) || !defined(KEYFALL_DEVICE_TEST)
#define KEYFALL_OFFLINE
#endif
#include "../audio.cpp"
#include <iostream>

using namespace kf;
using sound::Renderer;
using sound::rate;

static void check(bool condition, const char* text) {
    if (!condition) throw std::runtime_error(text);
}

static bool almostEqual(double a,double b) { return std::abs(a-b)<1e-6; }

struct Levels {
    double left=0,right=0;
    int peak=0;
    int clips=0;
    double rms() const { return std::sqrt((left+right)*.5); }
};

static Levels render(Renderer& r,int frames) {
    std::vector<int16_t> pcm(frames*2);
    r.render(pcm.data(),frames);
    Levels l;
    for (int i=0; i<frames*2; ++i) {
        const int magnitude = std::abs(int(pcm[i]));
        (i%2 ? l.right : l.left) += double(magnitude)*magnitude/frames;
        l.peak = std::max(l.peak,magnitude);
        if (magnitude>=32767) ++l.clips;
    }
    return l;
}

static std::shared_ptr<Score> fixture() {
    auto s = std::make_shared<Score>();
    s->parts = {{0,0,0,L"Piano"},{1,0,48,L"Strings"},{2,9,128,L"Drums"}};
    s->duration = 2.;
    s->keyboardParts = {0};
    s->notes = {
        {0,.1,.4,48,96,0}, // pedal held to .4
        {.01,.16,.2,60,106,0},
        {.25,.65,.68,48,110,0}, // same-key retrigger during pedal
        {.4,.45,.45,38,95,2},
        {.75,1.3,1.3,64,100,1},
        {1.5,1.7,1.7,65,112,1}
    };
    s->maxRelease={.4,.4,.68,.68,1.3,1.7};
    s->controls = {{.1,0,7,90},{.2,0,10,127},{.3,0,11,45},{.4,0,128,11264},
                   {.6,0,121,0},{.7,0,10,64}};
    return s;
}

static void testInstruments(Renderer& r) {
    auto s = std::make_shared<Score>();
    s->duration = 1.5;
    s->parts = {{0,0,0,L"Instruments"}};
    s->notes = {{0,.55,.55,60,110,0}};
    auto m = Mix::original(*s);
    int voices=0,minPeak=32767,maxPeak=0,clips=0;
    double quietest=1e9,loudest=0;
    for (int program=0; program<=128; ++program) {
        if ((program>=96 && program<=103) || (program>=120 && program<=127)) continue;
        m.parts[0].program=program;
        s->notes[0].pitch = program==128 ? 36 : 60;
        r.load(s,m);
        r.play();
        auto l = render(r,rate/2);
        if (l.peak<4 || l.rms()<1) throw std::runtime_error("Silent program "+std::to_string(program));
        if (program==0) std::cout << "Piano peak=" << l.peak << " RMS=" << l.rms() << "\n";
        minPeak=std::min(minPeak,l.peak);
        maxPeak=std::max(maxPeak,l.peak);
        quietest=std::min(quietest,l.rms());
        loudest=std::max(loudest,l.rms());
        clips+=l.clips;
        ++voices;
    }
    check(voices==113,"Missing instrument");
    check(clips==0,"Clipped sample");
    std::cout << voices << " presets, peak " << minPeak << ".." << maxPeak
              << ", RMS " << quietest << ".." << loudest << ", clipped samples " << clips << "\n";
}

static void testTransport(Renderer& r) {
    auto s = fixture();
    auto mix = Mix::original(*s);
    r.load(s,mix);
    check(!r.state.playing && !r.active() && almostEqual(r.state.position,0),"Initial state");
    r.play();
    check(render(r,rate/5).peak>0,"No piano");
    check(almostEqual(r.state.position,.2) && r.rack->parts[0].owner[48]==0,"Pedal on");
    render(r,rate/4);
    check(r.rack->parts[0].owner[48]==2,"Pedal off cut off retrigger");
    r.seek(.5);
    check(r.rack->parts[0].owner[48]==2 && r.rack->parts[2].owner[38]==-1,"Seek note chase");
    check(r.channels[0].bend==11264 && almostEqual(r.channels[0].expression,45./127) &&
          almostEqual(r.channels[0].level,90./127) && almostEqual(r.channels[0].pan,1),"CC seek");
    r.seek(.42);
    check(r.rack->parts[2].owner[38]==-1,"Seek replayed drums");
    r.seek(.61);
    check(r.channels[0].bend==8192 && r.channels[0].expression==1,"CC reset");
    r.pause();
    check(render(r,rate/8).peak==0 && !r.active() && almostEqual(r.state.position,.61),"Pause silence");
    r.seek(0);
    r.play();
    r.speed=2;
    render(r,rate/4);
    check(almostEqual(r.state.position,.5),"Speed");
    r.setLoop({.75,1.25,true});
    check(almostEqual(r.state.position,.75),"Loop entry");
    render(r,rate/4+441);
    check(almostEqual(r.state.position,.77),"Loop wrap");
    r.setLoop({.8,.85,true});
    check(!r.loop.enabled,"Short loop");
    render(r,rate);
    check(almostEqual(r.state.position,s->duration) && !r.state.playing,"Natural end");
    r.play();
    check(almostEqual(r.state.position,0),"Restart");
    r.pause();
    r.key(60,100,0);
    check(r.state.pressed[60] && render(r,rate/10).peak>0,"Live key");
    r.key(60,0,-1);
    check(!r.state.pressed.any(),"Note release");
    r.key(61,100,0);
    r.clearKeys();
    check(!r.state.pressed.any(),"Clear keys");
    r.setLoop({0,.5,true});
    r.setPractice(true);
    r.volume=.4f;
    r.load(s,mix);
    check(!r.practice && !r.loop.enabled && r.speed==1 && almostEqual(r.volume,.4),"Replacing song");
    r.volume=.8f;
}

static void testMix(Renderer& r) {
    auto s = fixture();
    auto mix = Mix::original(*s);
    r.load(s,mix);
    r.play();
    auto level = render(r,rate/10).rms();
    r.seek(0);
    r.volume=.4f;
    check(std::abs(render(r,rate/10).rms()/level-.5)<.01,"Master gain");
    r.volume=.8f;
    r.seek(0);
    mix.parts[0].volume=.25f;
    r.setMix(mix);
    check(std::abs(render(r,rate/10).rms()/level-.25)<.01,"Track gain");
    mix.parts[0].mute=true;
    r.setMix(mix);
    check(almostEqual(r.state.position,.1) && render(r,rate/10).peak==0,"Mute and position");
    mix.parts[0].mute=false;
    mix.parts[1].solo=true;
    r.setMix(mix);
    check(render(r,rate/4).peak==0,"Solo suppression");
    r.seek(.75);
    check(render(r,rate/4).peak>0,"Solo output");
    mix.parts[1].program=4;
    r.setMix(mix);
    check(r.rack->parts[1].font==r.banks.get(4) && render(r,rate/8).peak>0,"Switch program");
    mix.parts[1].program=96;
    bool rejected=false;
    try { r.setMix(mix); } catch(const std::runtime_error&) { rejected=true; }
    check(rejected && r.rack->mix.parts[1].program==4 && r.state.playing,"Invalid preset damaged playback");
}

static void testPractice(Renderer& r) {
    auto s = fixture();
    auto mix = Mix::original(*s);
    r.load(s,mix);
    r.setPractice(true);
    r.play();
    check(r.state.playing && r.state.waiting.count()==2 && r.state.waiting[48] && r.state.waiting[60],"Wait chord");
    check(render(r,rate/10).peak==0 && almostEqual(r.state.position,0),"Wait freeze");
    r.key(55,100,0);
    check(r.state.waiting.count()==2,"Wrong key");
    r.key(48,100,0);
    check(r.state.waiting.count()==1 && r.state.waiting[60],"Partial chord");
    r.key(60,100,0);
    check(r.state.waiting.none() && render(r,rate/2).peak>0,"Resume");
    check(almostEqual(r.state.position,.25) && r.state.waiting[48],"Next group");
    r.key(48,100,0);
    render(r,rate);
    check(almostEqual(r.state.position,.75) && r.state.waiting[64],"Skip drums");
    r.setPractice(false);
    render(r,rate/10);
    check(almostEqual(r.state.position,.85) && r.state.waiting.none(),"Leave practice");
    mix.low=false;
    r.setMix(mix);
    r.setPractice(true);
    r.seek(0);
    render(r,rate/10);
    check(almostEqual(r.state.position,.01) && r.state.waiting[60] && !r.state.waiting[48],"Right hand only");
    r.setLoop({.75,1.4,true});
    r.key(64,100,1);
    render(r,rate);
    check(almostEqual(r.state.position,.75) && r.state.waiting[64],"Practice loop");
}

#ifdef KEYFALL_DEMOS
static void testDemos(Renderer& r,const fs::path& directory) {
    for (auto file : {"Glimmer.mid","Nocturne.mid"}) {
        auto s = std::make_shared<Score>(readMidi(directory / file));
        r.load(s,Mix::original(*s));
        r.play();
        auto l = render(r,int((s->duration+1)*rate));
        check(l.peak>0 && !l.clips && !r.state.playing && almostEqual(r.state.position,s->duration),"Demo render");
        std::cout << file << " notes=" << s->notes.size() << " seconds=" << s->duration
                  << " RMS=" << l.rms() << " peak=" << l.peak << "\n";
    }
}
#endif

#ifdef KEYFALL_WAVEOUT
static void testDevice(const fs::path& directory) {
    using namespace std::chrono_literals;
    Audio audio(directory);
    auto score=fixture();
    audio.setVolume(0); // Keep the entire check silent, independent of system volume.
    audio.load(score,Mix::original(*score));
    audio.play();
    auto awaitPosition = [&](double position) {
        for (int i=0; i<300; ++i) {
            if (audio.read().position>position) return;
            std::this_thread::sleep_for(10ms);
        }
        throw std::runtime_error("WinMM queue did not advance");
    };
    awaitPosition(.25);
    audio.pause();
    auto paused = audio.read().position;
    std::this_thread::sleep_for(50ms);
    check(almostEqual(audio.read().position,paused),"WinMM pause");
    audio.seek(0);
    audio.setPractice(true);
    audio.play();
    check(audio.read().waiting.count()==2,"WinMM wait");
    audio.key(48,100,0);
    audio.key(60,100,0);
    awaitPosition(.1);
    audio.setPractice(false);
    audio.setSpeed(2);
    for (int i=0; i<30; ++i) {
        audio.seek(.25);
        std::this_thread::sleep_for(3ms);
    }
    awaitPosition(.75);
    std::cout << "WinMM OK: clock, pause, practice, restart, rapid seeks\n";
}
#endif

int main(int argc,char** argv) try {
    fs::path directory=argc>1 ? argv[1] : "Resources/Banks";
    Renderer r(directory);
    testInstruments(r);
    testTransport(r);
    testMix(r);
    testPractice(r);
#ifdef KEYFALL_DEMOS
    testDemos(r,directory.parent_path());
#endif
#ifdef KEYFALL_WAVEOUT
    testDevice(directory);
#endif
    auto s=fixture();
    bool missing=false;
    try {
        Audio audio(directory/"missing");
        audio.load(s,Mix::original(*s));
    } catch (const std::runtime_error&) { missing=true; }
    check(missing,"Missing bank");
    std::cout << "OK: transport, sustain, CC, mix, loop, practice, live keys, missing bank\n";
    return 0;
} catch(const std::exception& e) {
    std::cerr << "FAIL: " << e.what() << "\n";
    return 1;
}
