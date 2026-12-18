#pragma once
#include "model.hpp"
namespace kf {
class Audio {
    struct Impl;
    std::unique_ptr<Impl> p;
public:
    explicit Audio(const fs::path& banks); // folder containing GM*.sf2
    ~Audio();
    void load(std::shared_ptr<const Score> score, const Mix& mix); // paused at 0, resets loop, practice and speed, keeps master volume
    void setMix(const Mix& mix); // program, volume, mute or solo, maintain playback position
    void setLoop(Loop loop);
    void setSpeed(double value);
    void setVolume(float value); // 0..1
    void setPractice(bool enabled);
    void play();
    void pause();
    void seek(double pos);
    void key(int pitch, int velocity, int part); // 0 releases
    void clearKeys();
    Playback read() const;
};
}
