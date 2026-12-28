// ICONIC HEIST: вкладка «ICONIC HEIST» в Mod Settings, отметка игровой сессии
// и защита участников погони/перестрелки от ложной агрессии на Ви и ложного розыска.
//
// Без Mod Settings файл тоже компилируется (@if ModuleExists): тогда частота
// выбирается в оверлее CET (вкладка Settings).
// CET-часть читает и обновляет этот класс в director.lua и init.lua.

enum PoliceChaseFrequency {
  Low = 0,
  Medium = 1,
  Often = 2
}

public class PoliceChaseSettings extends ScriptableSystem {

  // 0.20.0: расписание фиксированное (director.lua), пункт из меню убран
  public let frequency: PoliceChaseFrequency = PoliceChaseFrequency.Medium;

  @runtimeProperty("ModSettings.mod", "ICONIC HEIST")
  @runtimeProperty("ModSettings.category", "Мод")
  @runtimeProperty("ModSettings.category.order", "0")
  @runtimeProperty("ModSettings.displayName", "Мод включён")
  @runtimeProperty("ModSettings.description", "Выключено: погони не запускаются, текущая сцена удаляется.")
  public let modEnabled: Bool = true;

  @runtimeProperty("ModSettings.mod", "ICONIC HEIST")
  @runtimeProperty("ModSettings.category", "Мод")
  @runtimeProperty("ModSettings.category.order", "0")
  @runtimeProperty("ModSettings.displayName", "Культовые импланты")
  @runtimeProperty("ModSettings.description", "Выключено: с бандита выпадает только записка.")
  public let implantDrop: Bool = true;

  // система создаётся заново в каждой игровой сессии (после загрузки): новое
  // число - сигнал для CET, что прежняя сцена исчезла
  private let m_sessionStamp: Int32;

  // 0.20.2: какое оружие Amazon V уже подобрал (битовая маска, хранится в сейве)
  private persistent let m_amazonMask: Int32;

  public func GetAmazonMask() -> Int32 {
    return this.m_amazonMask;
  }

  public func SetAmazonMask(mask: Int32) -> Void {
    this.m_amazonMask = mask;
  }

  // реестр сущностей текущего события ICONIC HEIST
  private let m_eventActive: Bool;
  private let m_angryAtPlayer: Bool;
  private let m_suspects: array<EntityID>;
  private let m_suspectVehicles: array<EntityID>;
  private let m_officers: array<EntityID>;
  private let m_officerVehicles: array<EntityID>;

  @if(ModuleExists("ModSettingsModule"))
  private func OnAttach() -> Void {
    this.m_sessionStamp = RandRange(1, 1000000000);
    ModSettings.RegisterListenerToClass(this);
  }

  @if(!ModuleExists("ModSettingsModule"))
  private func OnAttach() -> Void {
    this.m_sessionStamp = RandRange(1, 1000000000);
  }

  @if(ModuleExists("ModSettingsModule"))
  private func OnDetach() -> Void {
    ModSettings.UnregisterListenerToClass(this);
  }

  @if(!ModuleExists("ModSettingsModule"))
  private func OnDetach() -> Void {}

  public func GetSessionStamp() -> Int32 {
    return this.m_sessionStamp;
  }

  public func IsModEnabled() -> Bool {
    return this.modEnabled;
  }

  public func IsImplantDrop() -> Bool {
    return this.implantDrop;
  }

  public func GetFrequency() -> Int32 {
    return EnumInt(this.frequency);
  }

  @if(ModuleExists("ModSettingsModule"))
  public func HasModSettings() -> Bool {
    return true;
  }

  @if(!ModuleExists("ModSettingsModule"))
  public func HasModSettings() -> Bool {
    return false;
  }

  // ===== Реестр участников погони и перестрелки =====

  public func ClearEventRegistry() -> Void {
    this.m_eventActive = false;
    this.m_angryAtPlayer = false;
    ArrayClear(this.m_suspects);
    ArrayClear(this.m_suspectVehicles);
    ArrayClear(this.m_officers);
    ArrayClear(this.m_officerVehicles);
  }

  public func SetEventState(active: Bool, angryAtPlayer: Bool) -> Void {
    this.m_eventActive = active;
    this.m_angryAtPlayer = angryAtPlayer;
  }

  public func RegisterSuspect(id: EntityID) -> Void {
    if EntityID.IsDefined(id) && !ArrayContains(this.m_suspects, id) {
      ArrayPush(this.m_suspects, id);
    }
  }

  public func RegisterSuspectVehicle(id: EntityID) -> Void {
    if EntityID.IsDefined(id) && !ArrayContains(this.m_suspectVehicles, id) {
      ArrayPush(this.m_suspectVehicles, id);
    }
  }

  public func RegisterOfficer(id: EntityID) -> Void {
    if EntityID.IsDefined(id) && !ArrayContains(this.m_officers, id) {
      ArrayPush(this.m_officers, id);
    }
  }

  public func RegisterOfficerVehicle(id: EntityID) -> Void {
    if EntityID.IsDefined(id) && !ArrayContains(this.m_officerVehicles, id) {
      ArrayPush(this.m_officerVehicles, id);
    }
  }

  public func IsEventActive() -> Bool {
    return this.m_eventActive;
  }

  public func IsAngryAtPlayer() -> Bool {
    return this.m_angryAtPlayer;
  }

  public func IsEventSuspect(id: EntityID) -> Bool {
    return this.m_eventActive && EntityID.IsDefined(id) && ArrayContains(this.m_suspects, id);
  }

  public func IsEventSuspectVehicle(id: EntityID) -> Bool {
    return this.m_eventActive && EntityID.IsDefined(id) && ArrayContains(this.m_suspectVehicles, id);
  }

  public func IsEventSuspectOrVehicle(id: EntityID) -> Bool {
    return this.m_eventActive && EntityID.IsDefined(id) && (ArrayContains(this.m_suspects, id) || ArrayContains(this.m_suspectVehicles, id));
  }

  public func IsEventOfficer(id: EntityID) -> Bool {
    return this.m_eventActive && EntityID.IsDefined(id) && ArrayContains(this.m_officers, id);
  }

  public func IsEventOfficerVehicle(id: EntityID) -> Bool {
    return this.m_eventActive && EntityID.IsDefined(id) && ArrayContains(this.m_officerVehicles, id);
  }

  public final static func GetInstance(game: GameInstance) -> ref<PoliceChaseSettings> {
    if !GameInstance.IsValid(game) {
      return null;
    }
    return GameInstance.GetScriptableSystemsContainer(game).Get(n"PoliceChaseSettings") as PoliceChaseSettings;
  }

  // Правоохранитель нашего события (NCPD или Militech), относящийся к сцене ICONIC HEIST
  public final static func IsEventLawUnit(puppet: wref<ScriptedPuppet>) -> Bool {
    let sys: ref<PoliceChaseSettings>;
    if !IsDefined(puppet) {
      return false;
    }
    sys = PoliceChaseSettings.GetInstance(puppet.GetGame());
    if !IsDefined(sys) || !sys.IsEventActive() {
      return false;
    }
    return sys.IsEventOfficer(puppet.GetEntityID());
  }

  // Правоохранитель нашего события (NCPD или Militech), который ещё НЕ был
  // спровоцирован прямыми действиями игрока (не атакует Ви).
  public final static func IsProtectedLawUnit(puppet: wref<ScriptedPuppet>) -> Bool {
    let sys: ref<PoliceChaseSettings>;
    if !IsDefined(puppet) {
      return false;
    }
    sys = PoliceChaseSettings.GetInstance(puppet.GetGame());
    if !IsDefined(sys) || !sys.IsEventActive() || sys.IsAngryAtPlayer() {
      return false;
    }
    if !sys.IsEventOfficer(puppet.GetEntityID()) {
      return false;
    }
    return true;
  }
}

// 0. Отключение ванильного ИИ системы розыска (Prevention AI) для наших сценарных
//    экипажей NCPD (по аналогии с ванильным тегом Scripted_Patrol):
//    когда у Ви нет звёзд розыска, ванильное дерево поведения NCPD запускает
//    JoinTrafficInPoliceVehicle -> сбрасывает команды погони/следования, включает
//    AIVehiclePanicCommand (резкий обгон бандитов на спавне и уезд в закат) и
//    запрашивает деспавн машины. Исключаем наших офицеров из этого дерева, пока они
//    участвуют в событии ICONIC HEIST и не ведут преследование самого Ви.
@wrapMethod(IsNPCInPrevention)
protected func Check(context: ScriptExecutionContext) -> AIbehaviorConditionOutcomes {
  let puppet: ref<ScriptedPuppet> = AIBehaviorScriptBase.GetPuppet(context);
  if PoliceChaseSettings.IsEventLawUnit(puppet) {
    return AIbehaviorConditionOutcomes.False;
  }
  return wrappedMethod(context);
}

@wrapMethod(IsNPCInActivePoliceChase)
protected func Check(context: ScriptExecutionContext) -> AIbehaviorConditionOutcomes {
  let puppet: ref<ScriptedPuppet> = AIBehaviorScriptBase.GetPuppet(context);
  if PoliceChaseSettings.IsEventLawUnit(puppet) {
    return AIbehaviorConditionOutcomes.False;
  }
  return wrappedMethod(context);
}

@wrapMethod(JoinTrafficInPoliceVehicle)
protected func Activate(context: ScriptExecutionContext) -> Void {
  let puppet: ref<ScriptedPuppet> = AIBehaviorScriptBase.GetPuppet(context);
  if PoliceChaseSettings.IsEventLawUnit(puppet) {
    return;
  }
  wrappedMethod(context);
}

@wrapMethod(JoinTrafficInPoliceVehicle)
protected func Update(context: ScriptExecutionContext) -> AIbehaviorUpdateOutcome {
  let puppet: ref<ScriptedPuppet> = AIBehaviorScriptBase.GetPuppet(context);
  if PoliceChaseSettings.IsEventLawUnit(puppet) {
    return AIbehaviorUpdateOutcome.FAILURE;
  }
  return wrappedMethod(context);
}

@wrapMethod(ScriptedPuppet)
public final func TryRegisterToPrevention() -> Void {
  if PoliceChaseSettings.IsEventLawUnit(this) {
    return;
  }
  wrappedMethod();
}

// 1. Зрительное обнаружение: нейтральные к Ви офицеры NCPD и бойцы Militech из
//    события не заполняют шкалу обнаружения на игрока просто из-за того, что Ви
//    ведёт бой с бандитами или держит оружие поблизости.
@wrapMethod(SenseComponent)
public final func ShouldStartDetectingPlayer(player: ref<PlayerPuppet>) -> Bool {
  let ownerPuppet: wref<ScriptedPuppet> = this.GetOwnerPuppet();
  if PoliceChaseSettings.IsProtectedLawUnit(ownerPuppet) {
    return false;
  }
  return wrappedMethod(player);
}

// 2. Событие обнаружения: блокируем запуск боя против Ви при визуальном контакте
//    или во время перестрелки с бандитами, пока Ви не спровоцировал правоохранителей.
@wrapMethod(ReactionManagerComponent)
protected cb func OnDetectedEvent(evt: ref<OnDetectedEvent>) -> Bool {
  let ownerPuppet: ref<ScriptedPuppet> = this.GetOwnerPuppet();
  if IsDefined(evt) && IsDefined(evt.target) && evt.target.IsPlayer() && PoliceChaseSettings.IsProtectedLawUnit(ownerPuppet) {
    return false;
  }
  return wrappedMethod(evt);
}

// 3. Звуковые и визуальные боевые стимулы (выстрелы, взрывы, крики, трупы бандитов,
//    близкая дистанция — в том числе с учётом расширенных радиусов из GunshotReactions.reds):
//    правоохранители события игнорируют побочные стимулы от боя Ви с бандитами.
@wrapMethod(ReactionManagerComponent)
public func ShouldIgnoreCombatStim(stimType: gamedataStimType, instigator: wref<ScriptedPuppet>, source: wref<ScriptedPuppet>, sourcePos: Vector4, canDelay: Bool, out canIgnoreOnlyDueToDelay: Bool, out canIgnorePlayerCombatStim: Bool, log: Bool) -> Bool {
  let ownerPuppet: ref<ScriptedPuppet> = this.GetOwnerPuppet();
  if PoliceChaseSettings.IsProtectedLawUnit(ownerPuppet) {
    if (IsDefined(source) && source.IsPlayer()) || (IsDefined(instigator) && instigator.IsPlayer()) {
      canIgnoreOnlyDueToDelay = false;
      canIgnorePlayerCombatStim = true;
      return true;
    }
  }
  return wrappedMethod(stimType, instigator, source, sourcePos, canDelay, canIgnoreOnlyDueToDelay, canIgnorePlayerCombatStim, log);
}

// 4. Защита от смены пресета реакции при высадке из машины: у бойцов Militech
//    базовый пресет — корпоративный агрессивный, и MapReactionPreset при выходе из авто
//    возвращал его вместо полицейского пресета.
@wrapMethod(ReactionManagerComponent)
private final func MapReactionPreset(const mappingName: script_ref<String>) -> Void {
  let ownerPuppet: ref<ScriptedPuppet> = this.GetOwnerPuppet();
  wrappedMethod(mappingName);
  if PoliceChaseSettings.IsProtectedLawUnit(ownerPuppet) && !ownerPuppet.IsPrevention() {
    // бойцы Arasaka не получают полицейский пресет
    if Equals(TweakDBInterface.GetCharacterRecord(ownerPuppet.GetRecordID()).Affiliation().Type(), gamedataAffiliation.Arasaka) {
      return;
    }
    this.m_reactionPreset = TweakDBInterface.GetReactionPresetRecord(t"ReactionPresets.Police_Aggressive");
    if IsDefined(this.m_reactionPreset) {
      this.m_presetName = this.m_reactionPreset.EnumName();
      ownerPuppet.SetReactionPresetID(this.m_reactionPreset.GetID());
      ownerPuppet.RefreshCachedReactionPresetData();
    }
  }
}

// 5. Защита от общей помощи внутри группы отношений (GunshotReactions.reds убирает
//    проверку !targetOfTarget.IsPlayer()): правоохранители события никогда не вступают
//    в бой против Ви на стороне бандитов и не агрятся на Ви, пока он не в розыске.
@wrapMethod(ReactionManagerComponent)
private func ShouldHelpTargetFromSameAttitudeGroup(target: wref<GameObject>, targetOfTarget: wref<GameObject>) -> Bool {
  let ownerPuppet: ref<ScriptedPuppet> = this.GetOwnerPuppet();
  let sys: ref<PoliceChaseSettings>;
  if IsDefined(ownerPuppet) && IsDefined(target) {
    sys = PoliceChaseSettings.GetInstance(ownerPuppet.GetGame());
    if IsDefined(sys) && sys.IsEventActive() {
      // Правоохранители никогда не помогают подозреваемым бандитам
      if sys.IsEventOfficer(ownerPuppet.GetEntityID()) && sys.IsEventSuspect(target.GetEntityID()) {
        return false;
      }
      // Бандиты никогда не помогают правоохранителям
      if sys.IsEventSuspect(ownerPuppet.GetEntityID()) && sys.IsEventOfficer(target.GetEntityID()) {
        return false;
      }
      // Непровоцированные правоохранители события не вступают в бой против Ви через чужой таргет
      if IsDefined(targetOfTarget) && targetOfTarget.IsPlayer() && PoliceChaseSettings.IsProtectedLawUnit(ownerPuppet) {
        return false;
      }
    }
  }
  return wrappedMethod(target, targetOfTarget);
}

// 6. Поведенческая задача запуска боя от стимула (например, при гибели бандита от рук Ви,
//    когда attackInstigator указывает на игрока): блокируем смену отношения на враждебное
//    для непровоцированных правоохранителей события.
@wrapMethod(TriggerCombatAgainstStimTarget)
protected func Activate(context: ScriptExecutionContext) -> Void {
  let puppet: ref<ScriptedPuppet> = AIBehaviorScriptBase.GetPuppet(context);
  let stimReactionComp: ref<ReactionManagerComponent>;
  let activeReactionData: ref<AIReactionData>;
  let stimTarget: wref<GameObject>;
  let instigatorObj: wref<GameObject>;
  if PoliceChaseSettings.IsProtectedLawUnit(puppet) {
    stimReactionComp = puppet.GetStimReactionComponent();
    stimTarget = ScriptExecutionContext.GetArgumentObject(context, n"StimTarget");
    if IsDefined(stimReactionComp) {
      activeReactionData = stimReactionComp.GetActiveOrDesiredReactionData();
      if IsDefined(activeReactionData) {
        instigatorObj = activeReactionData.stimInvestigateData.attackInstigator as GameObject;
      }
    }
    if (IsDefined(instigatorObj) && instigatorObj.IsPlayer()) || (!IsDefined(instigatorObj) && IsDefined(stimTarget) && stimTarget.IsPlayer()) {
      return;
    }
  }
  wrappedMethod(context);
}

// 7. Передача угрозы EnemyThreatDetected: когда Ви атакует бандита, движок рассылает
//    окружающим NPC событие EnemyThreatDetected с threat = Player, которое в ванили
//    вызывает TryChangingAttitudeToHostile(owner, player). Блокируем это для наших
//    непровоцированных правоохранителей. Прямой урон Ви по офицеру идёт через OnHit, а не сюда.
@wrapMethod(TargetTrackingExtension)
protected cb func OnEnemyThreatDetected(th: ref<EnemyThreatDetected>) -> Bool {
  let owner: ref<ScriptedPuppet>;
  let threat: wref<GameObject>;
  if IsDefined(th) {
    owner = th.owner as ScriptedPuppet;
    threat = th.threat as GameObject;
    if IsDefined(owner) && IsDefined(threat) && threat.IsPlayer() && PoliceChaseSettings.IsProtectedLawUnit(owner) {
      return false;
    }
  }
  return wrappedMethod(th);
}

// 8. Система розыска (PreventionSystem): стрельба, скрипты, взрывы и таран против
//    преследуемых бандитов и их машины НЕ дают звёзд розыска Ви. При этом урон по
//    гражданским, офицерам NCPD, бойцам Militech или их машинам работает штатно.
@wrapMethod(PreventionSystem)
public final static func ShouldPreventionSystemReactToAttack(target: wref<GameObject>, attackTime: Float, istargetDefeated: Bool) -> Bool {
  let sys: ref<PoliceChaseSettings>;
  if IsDefined(target) {
    sys = PoliceChaseSettings.GetInstance(target.GetGame());
    if IsDefined(sys) && sys.IsEventSuspectOrVehicle(target.GetEntityID()) {
      return false;
    }
    // шальные попадания по копам события не дают розыска, пока Ви не напал намеренно
    if IsDefined(sys) && !sys.IsAngryAtPlayer() && (sys.IsEventOfficer(target.GetEntityID()) || sys.IsEventOfficerVehicle(target.GetEntityID())) {
      return false;
    }
  }
  return wrappedMethod(target, attackTime, istargetDefeated);
}

@wrapMethod(PreventionSystem)
protected final func OnDamageInput(request: ref<PreventionDamageRequest>) -> Void {
  let sys: ref<PoliceChaseSettings>;
  if IsDefined(request) {
    sys = PoliceChaseSettings.GetInstance(this.GetGame());
    if IsDefined(sys) && sys.IsEventSuspectOrVehicle(request.targetID) {
      return;
    }
    if IsDefined(sys) && !sys.IsAngryAtPlayer() && (sys.IsEventOfficer(request.targetID) || sys.IsEventOfficerVehicle(request.targetID)) {
      return;
    }
  }
  wrappedMethod(request);
}

// Взрыв машины бандитов в ходе погони или перестрелки не считается уничтожением
// гражданского транспорта и не вешает звезду розыска.
@wrapMethod(PreventionSystem)
public final static func NotifyVehicleExplosion(veh: ref<VehicleObject>) -> Void {
  let sys: ref<PoliceChaseSettings>;
  if IsDefined(veh) {
    sys = PoliceChaseSettings.GetInstance(veh.GetGame());
    if IsDefined(sys) && sys.IsEventSuspectVehicle(veh.GetEntityID()) {
      return;
    }
  }
  wrappedMethod(veh);
}

// 9. Свидетели (прохожие) не вызывают полицию из-за перестрелки события, пока Ви
//    сам не напал на правоохранителей. Урон по гражданским обрабатывается игрой
//    отдельно и по-прежнему даёт розыск.
@wrapMethod(CallPolice)
protected func Activate(context: ScriptExecutionContext) -> Void {
  let sys: ref<PoliceChaseSettings> = PoliceChaseSettings.GetInstance(ScriptExecutionContext.GetOwner(context).GetGame());
  if IsDefined(sys) && sys.IsEventActive() && !sys.IsAngryAtPlayer() {
    return;
  }
  wrappedMethod(context);
}
