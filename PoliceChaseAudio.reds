// PoliceChase: OPTIONAL standalone audio bridge for the CET side.
//
// Enable ONLY if the CET log shows 'AudioXL bridge unavailable' (fresh AudioXL
// install without the 'AudioXL.AudioXLLua' bridge). To enable: copy this file
// to  r6\scripts\PoliceChaseAudio\PoliceChaseAudio.reds  (replace the stub).
//
// Known caveat: the RedRequire checker (RedFunctions) may report a version
// mismatch between PoliceChaseAudio and AudioXL because of the import below.
// If that dialog appears, delete the file again - voice does not need it when
// 'AudioXL.AudioXLLua' exists.
//
// The class has its own RTTI name ('PoliceChaseAudio.PoliceChaseAudioBridge'),
// so it can never collide with another mod's type. It forwards to AudioXL's
// documented native API (AudioXLNative) and the game's audio system.
// The @if guard strips the class at compile time when AudioXL is absent.

module PoliceChaseAudio

@if(ModuleExists("AudioXL"))
import AudioXL.*

@if(ModuleExists("AudioXL"))
public class PoliceChaseAudioBridge extends ScriptableSystem {

  // 2D voice line through the game's audio system (the registered sound is a
  // first-class Wwise event). Returns false when the sound is not registered.
  public func Play(name: CName) -> Bool {
    if !AudioXLNative.Has(name) {
      return false;
    }
    GameInstance.GetAudioSystem(this.GetGameInstance()).Play(name);
    return true;
  }

  // 3D variant on an AudioXL emitter; gain is applied to the sound first
  // (the native PlayOn has no gain parameter).
  public func PlayOn(emitter: CName, name: CName, gain: Float) -> Bool {
    if !AudioXLNative.Has(name) {
      return false;
    }
    AudioXLNative.SetGain(name, gain);
    return AudioXLNative.PlayOn(emitter, name);
  }

  public func Stop(name: CName, fade: Float) -> Bool {
    return AudioXLNative.Stop(name, fade);
  }

  public func StopOn(emitter: CName, name: CName, fade: Float) -> Bool {
    return AudioXLNative.StopOn(emitter, name, fade);
  }

  public func SetGain(name: CName, gain: Float) -> Bool {
    return AudioXLNative.SetGain(name, gain);
  }

  public func AttachEmitter(name: CName, entity: ref<GameObject>) -> Bool {
    return AudioXLNative.AttachEmitter(name, entity);
  }
}
