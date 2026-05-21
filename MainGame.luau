-- MainGameScript.lua · Script · ServerScriptService
-- Orquesta los 3 mundos, selección de dificultad y marcador multijugador
-- ---------------------------------------------------------------------------

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local QueueManager      = require(game.ServerStorage.QueueManager)
local DataManager       = require(game.ServerStorage.DataManager)
local WorldManager      = require(game.ServerStorage.WorldManager)
local World2Manager     = require(game.ServerStorage.World2Manager)
local World3Manager     = require(game.ServerStorage.World3Manager)
local CoinsManager      = require(game.ServerStorage.CoinsManager)
local ConditionalGateServer = require(game.ServerStorage.ConditionalGateServer)
local TrueFalseQuizServer   = require(game.ServerStorage.TrueFalseQuizServer)

-- Esperar a que el sistema de transiciones esté listo
local Transitions
for i = 1, 30 do
	Transitions = _G.Transitions
	if Transitions then break end
	task.wait(0.1)
end
if not Transitions then
	warn("[MainGame] _G.Transitions no encontrado. Las transiciones visuales no funcionarán.")
	Transitions = {
		TeleportPlayer = function(player, pos) 
			local char = player.Character
			if char and char:FindFirstChild("HumanoidRootPart") then
				char.HumanoidRootPart.CFrame = CFrame.new(pos)
			end
		end,
		ShowNarrative = function() end,
	}
end


local GAME_CONFIG = {
	SpawnDelay         = 10,
	MaxQueueSize       = 5,
	QueueStartPosition = Vector3.new(0, 2.5, 75),
	QuarantinePosition = Vector3.new(0, 3.5, 44),
	RefugePosition     = Vector3.new(0, 3.5, -30),
	QueueSpacing       = 4,
	BridgeStartPos     = Vector3.new(230, 54, 20),
}

	local DIFFICULTY_CONFIG = {
	[1] = { name = "Facil",   duration = 90, maxNPCs = 2, entryDelay = 0.3,
		description = "Mas tiempo, menos NPCs." },
	[2] = { name = "Normal",  duration = 60, maxNPCs = 3, entryDelay = 0.3,
		description = "Experiencia equilibrada." },
	[3] = { name = "Dificil", duration = 45, maxNPCs = 4, entryDelay = 0.3,
		description = "Menos tiempo, mas NPCs. Para expertos!" },
}

local function evt(name)
	if not ReplicatedStorage:FindFirstChild(name) then
		Instance.new("RemoteEvent", ReplicatedStorage).Name = name
	end
	return ReplicatedStorage[name]
end

local ShowChallengeEvent  = evt("ShowChallengeEvent")
local AdmitSurvivorEvent  = evt("AdmitSurvivorEvent")
local StartGameEvent      = evt("StartGameEvent")
local EndGameEvent        = evt("EndGameEvent")
local TimerUpdateEvent    = evt("TimerUpdateEvent")
local SessionDataEvent    = evt("SessionDataEvent")
local PlayButtonEvent     = evt("PlayButtonEvent")
local FirstTimeCheckEvent = evt("FirstTimeCheckEvent")
local QuitGameEvent       = evt("QuitGameEvent")
local PlayerDataEvent     = evt("PlayerDataEvent")
local LeaderboardEvent    = evt("LeaderboardEvent")
local LeaderboardDataEvent= evt("LeaderboardDataEvent")
local DifficultyEvent     = evt("DifficultyEvent")
local DifficultyDataEvent = evt("DifficultyDataEvent")
local WorldChangedEvent   = evt("WorldChangedEvent")
local AITutorFeedbackEvent = evt("AITutorFeedback")
local RequestAIFeedbackEvent = evt("RequestAIFeedback")
local UpdateCompassEvent   = evt("UpdateCompass")
local World1ExitReached    = evt("World1ExitReached")
local NextChallengeRequest = evt("NextChallengeRequest")

local sessions = {}
local function getSession(player) return sessions[player.UserId] end

-- -- Fin de sesión -------------------------------------------------------------
local function endSession(player, reason, extraPoints)
	local s = getSession(player)
	if not s or not s.active then return end
	s.active = false

	if s.timerThread and reason ~= "timeout" then
		task.cancel(s.timerThread)
		s.timerThread = nil
	end

	local w = s.currentWorld or 1
	if w == 1 then QueueManager.StopSession()
	elseif w == 2 then World2Manager.StopForPlayer(player)
	elseif w == 3 then World3Manager.StopForPlayer(player)
	end

	-- Apagar brújula
	UpdateCompassEvent:FireClient(player, { target = nil })

	-- Restaurar movimiento inmediatamente si fue congelado por gas
	local char = player.Character
	if char then
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.WalkSpeed = 16
			hum.JumpPower = 50
		end
	end

	sessions[player.UserId] = nil

	-- Teletransportar al jugador de vuelta al spawn del Mundo 1
	-- (con delay para que la pantalla final se muestre primero)
	task.delay(1, function()
		if player and player.Parent then
			local char2 = player.Character
			if not char2 then char2 = player.CharacterAdded:Wait() end
			local hrp = char2:WaitForChild("HumanoidRootPart", 5)
			if hrp then
				hrp.CFrame = CFrame.lookAt(Vector3.new(10, 8, 44), Vector3.new(0, 8, 75))
			end
		end
	end)

	local totalPoints = s.points + (extraPoints or 0)
	local gameResult = {}
	if totalPoints > 0 or s.attempted > 0 then
		gameResult = DataManager.RecordGame(player, totalPoints)

		-- Actualizar perfil del cliente después de registrar puntos
		local profile = DataManager.GetLevelAndProfile(player)
		if profile then
			PlayerDataEvent:FireClient(player, profile)
		end
	end

	local pd2 = DataManager.Get(player)

	-- Determinar razón legible según el mundo donde murió
	local displayReason = reason
	if reason == "respawn" and w == 2 then
		displayReason = "defeat_w2"
	elseif reason == "respawn" and w == 3 then
		displayReason = "defeat_w3"
	end

	EndGameEvent:FireClient(player, {
		reason       = displayReason,
		solved       = s.solved,
		total        = s.totalNPCs,
		points       = totalPoints,
		attempted    = s.attempted,
		levelUp      = gameResult.levelUp,
		newLevel     = gameResult.newLevel,
		totalPoints  = pd2 and pd2.totalPoints or 0,
		streak       = pd2 and pd2.streak or 0,
		worldReached = w,
	})
end

-- -- Iniciar Mundo 1 -----------------------------------------------------------
local function startWorld1(player)
	local s = getSession(player)
	if not s or not s.active then return end
	s.currentWorld = 1
	local diff = DIFFICULTY_CONFIG[s.difficulty]

	-- Teletransportar al spawn del Mundo 1 (esperar a que el personaje exista)
	task.spawn(function()
		local char = player.Character
		if not char then
			char = player.CharacterAdded:Wait()
		end
		local hrp = char:WaitForChild("HumanoidRootPart", 10)
		if hrp then
			-- Mirar hacia la puerta de entrada donde llegan los NPCs (Z=75)
			hrp.CFrame = CFrame.lookAt(Vector3.new(10, 8, 44), Vector3.new(0, 8, 75))
		end
		-- Restaurar movimiento si fue congelado por gas
		local hum = char:FindFirstChildOfClass("Humanoid")
		if hum then
			hum.WalkSpeed = 16
			hum.JumpPower = 50
		end

		-- Asegurar que la cámara también mire hacia los NPCs
		local cam = workspace.CurrentCamera
		if cam then
			task.wait(0.1)
			cam.CFrame = CFrame.lookAt(cam.CFrame.Position, Vector3.new(0, 8, 75))
		end
	end)

	StartGameEvent:FireClient(player, {
		duration       = diff.duration,
		maxNPCs        = diff.maxNPCs,
		entryDelay     = diff.entryDelay,
		level          = s.difficulty,
		totalPoints    = DataManager.Get(player) and DataManager.Get(player).totalPoints or 0,
		world          = 1,
		difficultyName = diff.name,
	})

	-- Mostrar narrativa de entrada al Mundo 1 (solo primera vez)
	if player:GetAttribute("IsFirstTime") then
		Transitions.ShowNarrative(player, 1, "enter")
	end

	s.timerThread = task.spawn(function()
		local rem = diff.duration
		while rem > 0 and s.active and s.currentWorld == 1 do
			task.wait(1); rem = rem - 1
			if s.active then TimerUpdateEvent:FireClient(player, rem) end
		end
		if s.active and s.currentWorld == 1 then endSession(player, "timeout") end
	end)

	QueueManager.StartSession(diff.maxNPCs, diff.entryDelay, s.difficulty)
	print("[MainGame] " .. player.Name .. " inicio Mundo 1 | dif=" .. diff.name)
end

-- -- Transición 1 ? 2 ----------------------------------------------------------
local function transitionToWorld2(player)
	local s = getSession(player)
	if not s or not s.active then return end

	-- Evitar transición duplicada
	if s.currentWorld ~= 1 then return end

	-- Detener la sesión de NPCs
	QueueManager.StopSession()

	-- Apuntar la brújula hacia la puerta del refugio (entrada al corredor del lab)
	local puertaRefugio = Vector3.new(0, 5, -28)
	UpdateCompassEvent:FireClient(player, { target = puertaRefugio, label = "LABORATORIO" })

	-- Mostrar narrativa guiando al jugador hacia la puerta del refugio
	Transitions.ShowNarrative(player, 1, "exit")
	
	print("[MainGame] " .. player.Name .. " completó Mundo 1 — siguiendo la flecha a la puerta del refugio")
end

-- -- Transición 2 ? 3 ----------------------------------------------------------
local function transitionToWorld3(player)
	local s = getSession(player)
	if not s or not s.active then return end
	s.currentWorld = 3

	-- Limpiar monedas del Mundo 2 antes de teletransportar
	CoinsManager.ClearCoinsInWorld(2)

	-- Avisar al cliente del cambio de mundo
	ReplicatedStorage:WaitForChild("WorldChangedEvent"):FireClient(player, {
		fromWorld = 2,
		toWorld   = 3,
		teleport  = true,
		message   = "? Entrando al NÚCLEO del BUG-19...",
	})

	-- Teletransportar al NEXUS con fade
	Transitions.TeleportPlayer(player, Vector3.new(450, 4, 48), 2, 3)

	WorldManager.CompleteWorld(player, 2, function()
		-- Mostrar narrativa del Mundo 3 (solo primera vez)
		if player:GetAttribute("IsFirstTime") then
			Transitions.ShowNarrative(player, 3, "enter")
		end

		World3Manager.StartForPlayer(player, s.difficulty, function(w3Points, victory)
			local s3 = getSession(player)
			if s3 then s3.points = s3.points + w3Points end

			-- Usar task.spawn para evitar que StopForPlayer cancele el hilo actual
			task.spawn(function()
				-- Mostrar narrativa de victoria o derrota
				if victory then
					Transitions.ShowNarrative(player, 3, "victory")
				else
					Transitions.ShowNarrative(player, 3, "defeat")
				end

				endSession(player, victory and "victory" or "defeat_w3", 0)
			end)
		end)
	end)
end

-- -- Iniciar sesión ------------------------------------------------------------
local function startSession(player, difficulty)
	local existing = getSession(player)
	if existing and existing.active then endSession(player, "restart"); task.wait(0.2) end

	difficulty = math.clamp(difficulty or 2, 1, 3)
	sessions[player.UserId] = {
		active       = true,
		difficulty   = difficulty,
		currentWorld = 1,
		points       = 0,
		solved       = 0,
		attempted    = 0,
		totalNPCs    = 0,
		npcLimit     = DIFFICULTY_CONFIG[difficulty].maxNPCs,
		timerThread  = nil,
		allNPCsCompleted = false,
	}
	WorldManager.ResetPlayer(player)

	-- Resetear estado visual de todos los mundos para una partida nueva
	World2Manager.ResetWorldVisuals()
	World3Manager.ResetWorldVisuals()

	-- Resetear triggers de puertas/puente para la nueva partida
	player:SetAttribute("BridgeFakeDeath", nil)
	if _G.GameManager then
		if _G.GameManager.ResetRefugeDoor then _G.GameManager.ResetRefugeDoor() end
		if _G.GameManager.ResetLabExitTrigger then _G.GameManager.ResetLabExitTrigger() end
		if _G.GameManager.ResetNexusTeleport then _G.GameManager.ResetNexusTeleport() end
	end

	startWorld1(player)
end

-- -- Eventos -------------------------------------------------------------------
PlayButtonEvent.OnServerEvent:Connect(function(player)
	DifficultyDataEvent:FireClient(player, DIFFICULTY_CONFIG)
end)

DifficultyEvent.OnServerEvent:Connect(function(player, chosenDifficulty)
	if chosenDifficulty then
		startSession(player, chosenDifficulty)
	else
		DifficultyDataEvent:FireClient(player, DIFFICULTY_CONFIG)
	end
end)

AdmitSurvivorEvent.OnServerEvent:Connect(function(player, isCorrect, studentCodeFromClient)
	local s = getSession(player)
	if not s or not s.active then return end
	local w = s.currentWorld or 1

	if w == 1 then
		s.attempted = s.attempted + 1
		s.totalNPCs = s.totalNPCs + 1
		if isCorrect then
			s.solved = s.solved + 1
			s.points = s.points + 100
			-- Narrativa de progreso cuando el jugador corrige su primer robot
			if s.solved == 1 then
				Transitions.ShowNarrative(player, 1, "progress", s.solved, s.npcLimit)
			end
		end
		SessionDataEvent:FireClient(player, {
			points = s.points, solved = s.solved,
			attempted = s.attempted, maxNPCs = s.npcLimit
		})
		QueueManager.AdmitToRefuge()
		-- Ya NO llamamos transitionToWorld2 aquí automáticamente.
		-- La transición se dispara cuando el jugador pulse "Siguiente" en el
		-- último reto, o cuando el servidor detecte que attempted >= npcLimit.
		if s.attempted >= s.npcLimit then
			-- Marcar que ya completó todos los NPCs; la transición real
			-- ocurre cuando el cliente pulse "Siguiente" (último reto).
			s.allNPCsCompleted = true
			-- Cancelar timer ya que completó todos los retos
			if s.timerThread then task.cancel(s.timerThread); s.timerThread = nil end
			-- Activar brújula hacia la puerta del refugio
			local puertaRefugio = Vector3.new(0, 5, -28)
			UpdateCompassEvent:FireClient(player, { target = puertaRefugio, label = "SALIDA" })
		end
	elseif w == 2 then
		World2Manager.OnTerminalAnswer(player, isCorrect)
	elseif w == 3 then
		World3Manager.OnFragmentAnswer(player, isCorrect)
	end
end)

-- -- IA Tutora: solicitud de feedback por parte del jugador --------------------
RequestAIFeedbackEvent.OnServerEvent:Connect(function(player, studentCodeFromClient)
	local s = getSession(player)
	if not s or not s.active then return end
	local w = s.currentWorld or 1

	local receivedCode = typeof(studentCodeFromClient) == "string" and studentCodeFromClient or ""
	if w == 1 then
		QueueManager.SetLastStudentCode(receivedCode)
	elseif w == 2 then
		World2Manager.SetLastStudentCode(player, receivedCode)
	elseif w == 3 then
		World3Manager.SetLastStudentCode(player, receivedCode)
	end

	task.spawn(function()
		local AITutor = require(game.ServerStorage:WaitForChild("IATutor", 10))

		local currentChallenge, worldConcept
		if w == 1 then
			currentChallenge = QueueManager.GetCurrentChallenge()
			worldConcept = "Variables y operadores en Python"
		elseif w == 2 then
			currentChallenge = World2Manager.GetCurrentChallenge(player)
			worldConcept = "Condicionales y estructuras de control en Python"
		elseif w == 3 then
			currentChallenge = World3Manager.GetCurrentChallenge(player)
			worldConcept = "Funciones y Programación Orientada a Objetos en Python"
		end

		local studentCode = ""
		if w == 1 then
			studentCode = QueueManager.GetLastStudentCode() or ""
		elseif w == 2 then
			studentCode = World2Manager.GetLastStudentCode(player) or ""
		elseif w == 3 then
			studentCode = World3Manager.GetLastStudentCode(player) or ""
		end

		if currentChallenge and studentCode ~= "" then
			local feedback = AITutor.AnalyzeAttempt(currentChallenge, studentCode, worldConcept)
			AITutorFeedbackEvent:FireClient(player, {
				feedback = feedback,
				concept = worldConcept
			})
			print("[Ing.Volt] Feedback enviado a " .. player.Name)
		else
			AITutorFeedbackEvent:FireClient(player, {
				feedback = "Guardian, el Ing. V.H. Volt no pudo analizar tu codigo. Revisa cada linea: operadores, dos puntos, indentacion y nombres de variables.",
				concept = worldConcept or "Python"
			})
		end
	end)
end)

QuitGameEvent.OnServerEvent:Connect(function(player)
	local s = getSession(player)
	if s and s.active then endSession(player, "quit") end
end)

-- -- Cliente pulsa "Siguiente" — solicitar siguiente NPC o transicionar --------
NextChallengeRequest.OnServerEvent:Connect(function(player)
	print("[MainGame] NextChallengeRequest recibido de " .. player.Name)
	local s = getSession(player)
	if not s or not s.active then
		print("[MainGame] NextChallengeRequest ignorado — sin sesión activa")
		return
	end
	if s.currentWorld ~= 1 then
		print("[MainGame] NextChallengeRequest ignorado — mundo actual=" .. tostring(s.currentWorld))
		return
	end

	-- Si ya completó todos los NPCs, transicionar al Mundo 2
	if s.allNPCsCompleted then
		print("[MainGame] Todos los NPCs completados ? transicionar a Mundo 2")
		transitionToWorld2(player)
		return
	end

	-- Si hay más NPCs en cola, procesar el siguiente
	local progressed = QueueManager.RequestNext()
	print("[MainGame] RequestNext resultado: " .. tostring(progressed) .. " | queueSize=" .. #QueueManager.Queue)
	if not progressed then
		print("[MainGame] NextChallengeRequest sin NPCs en cola — esperando spawn")
	end
end)

-- -- Manejar salida del Mundo 1 (puerta del refugio) --------------------------
local function handleWorld1Exit(player: Player)
	local s = getSession(player)
	if not s or not s.active then return end
	if s.currentWorld ~= 1 then return end

	-- Ocultar la brújula
	UpdateCompassEvent:FireClient(player, { target = nil })

	-- Actualizar mundo a 2
	s.currentWorld = 2

	-- Marcar mundo 1 como completado y teletransportar al Lab
	WorldManager.CompleteWorld(player, 1, function()
		-- Teletransportar al Laboratorio
		Transitions.TeleportPlayer(player, Vector3.new(115, 2, 30), 2, 2)

		-- Notificar al cliente del cambio de mundo
		ReplicatedStorage:WaitForChild("WorldChangedEvent"):FireClient(player, {
			fromWorld = 1,
			toWorld   = 2,
			teleport  = true,
			message   = "? Has llegado al Laboratorio Infectado. ¡Repara las terminales!",
		})

		-- Mostrar narrativa del Mundo 2 (solo primera vez)
		if player:GetAttribute("IsFirstTime") then
			Transitions.ShowNarrative(player, 2, "enter")
		end

		print("[MainGame] " .. player.Name .. " entró al Laboratorio (Mundo 2)")

		World2Manager.StartForPlayer(player, s.difficulty, function(w2Points)
			local s2 = getSession(player)
			if s2 then
				s2.points = s2.points + w2Points
			end
			-- No transicionar automáticamente: el jugador debe seguir la flecha al puente.
		end)
	end)
end

-- -- Jugador alcanzó la salida del Mundo 1 (vía RemoteEvent) ------------------
World1ExitReached.OnServerEvent:Connect(function(player)
	handleWorld1Exit(player)
end)

FirstTimeCheckEvent.OnServerEvent:Connect(function(player, isFirst)
	print("[MainGame] " .. player.Name .. " primera vez=" .. tostring(isFirst))
	player:SetAttribute("IsFirstTime", isFirst)
end)

LeaderboardEvent.OnServerEvent:Connect(function(player)
	-- Enviar perfil primero para que la UI tenga datos actualizados
	local profile = DataManager.GetLevelAndProfile(player)
	if profile then
		PlayerDataEvent:FireClient(player, profile)
	end

	local lbData = DataManager.GetLeaderboard(player)
	LeaderboardDataEvent:FireClient(player, lbData)
end)

Players.PlayerAdded:Connect(function(player)
	sessions[player.UserId] = nil
	WorldManager.InitPlayer(player)

	-- Enviar datos de perfil al cliente al cargar
	local profile = DataManager.GetLevelAndProfile(player)
	if profile then
		PlayerDataEvent:FireClient(player, profile)
	end

	player.CharacterAdded:Connect(function()
		-- Si el jugador cayó del puente, es fake death: no terminar sesión
		if player:GetAttribute("BridgeFakeDeath") then
			player:SetAttribute("BridgeFakeDeath", nil)
			local char = player.Character
			if char then
				local hrp = char:FindFirstChild("HumanoidRootPart")
				if hrp and hrp:IsA("BasePart") then
					local puente = workspace:FindFirstChild("PuenteDatos")
					local startPlat = puente and puente:FindFirstChild("PlataformaInicio")
					local bridgeStart = startPlat and startPlat.Position + Vector3.new(0, 5, 0)
						or Vector3.new(230, 54, 20)
					hrp.CFrame = CFrame.new(bridgeStart)
					local hum = char:FindFirstChildOfClass("Humanoid")
					if hum then hum.Health = hum.MaxHealth end
				end
			end
			print("[MainGame] " .. player.Name .. " respawn por caída del puente — teletransportado de vuelta")
			return
		end

		local s = getSession(player)
		if s and s.active then endSession(player, "respawn") end
	end)
end)

Players.PlayerRemoving:Connect(function(player)
	local s = getSession(player)
	if s and s.active then endSession(player, "quit") end
	sessions[player.UserId] = nil
	WorldManager.RemovePlayer(player)
	World2Manager.StopForPlayer(player)
	World3Manager.StopForPlayer(player)
end)

-- -- Init ----------------------------------------------------------------------
task.wait(1)
QueueManager.Initialize(GAME_CONFIG)
World2Manager.SetupProximityPrompts()
World3Manager.SetupProximityPrompts()

--[[
-- Pre-calentamiento desactivado: con OpenAI los requests son baratos y
-- el fallback estático es suficiente red de seguridad si falla algo puntual.
-- Cuando llegue el primer jugador, los retos se generan bajo demanda.
-- task.delay(2, function()
-- 	ConditionalGateServer.PreheatCache(2)
-- 	ConditionalGateServer.PreheatCache(3)
-- 	TrueFalseQuizServer.PreheatCache(2)
-- 	TrueFalseQuizServer.PreheatCache(3)
-- 	print("[MainGame] Pre-calentamiento de caché IA iniciado para mundos 2 y 3")
-- end)
--]]


-- Inyectar callback de muerte por gas en World2Manager
World2Manager.SetOnGasDeath(function(player)
	-- Usar task.spawn para que endSession corra en un hilo nuevo,
	-- evitando que StopForPlayer (que cancela el hilo de gas) mate este hilo también
	task.spawn(function()
		endSession(player, "defeat_w2")
	end)
end)

print("[MainGame] Servidor listo - 3 mundos activos")

_G.GameManager = {
	QueueManager  = QueueManager,
	WorldManager  = WorldManager,
	World2Manager = World2Manager,
	World3Manager = World3Manager,
	GetSession    = getSession,
	OnWorld1ExitReached = handleWorld1Exit,
	OnBridgeReached = transitionToWorld3,
}