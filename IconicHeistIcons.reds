// ICONIC HEIST: значки копов на мини-карте, пока Ви на них не напал.
// Отдельный файл: при ошибке компиляции достаточно удалить папку IconicHeistIcons.

@wrapMethod(MinimapStealthMappinController)
protected func GetStateForAttitude(attitude: EAIAttitude, canSeePlayer: Bool) -> CName {
  if this.m_isAlive && PoliceChaseSettings.IsProtectedLawUnit(this.m_stealthMappin.GetGameObject() as ScriptedPuppet) {
    return n"Neutral";
  }
  return wrappedMethod(attitude, canSeePlayer);
}

@wrapMethod(MinimapStealthMappinController)
protected func GetPreventionMapinState() -> CName {
  if this.m_isAlive && PoliceChaseSettings.IsProtectedLawUnit(this.m_stealthMappin.GetGameObject() as ScriptedPuppet) {
    return n"Neutral";
  }
  return wrappedMethod();
}
