// PoliceChase: audio bridge is DISABLED in this build (safe stub).
//
// Why: the RedRequire checker (RedFunctions) reads `import` lines under
// r6\scripts and links mods through version markers. A bridge file importing
// AudioXL was reported as "PoliceChaseAudio and AudioXL are versions that do
// not match", which failed the compile for ALL scripts.
//
// The CET mod plays voice through the game's own 'AudioXL.AudioXLLua' bridge
// (present when AudioXL is installed). If a fresh install ever logs
// 'AudioXL bridge unavailable', copy optional/PoliceChaseAudio.reds from the
// archive into this folder instead of this file.

module PoliceChaseAudio

public class PoliceChaseAudioDisabled {}
