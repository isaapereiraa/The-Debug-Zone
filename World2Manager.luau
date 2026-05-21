-- World2Manager.lua · ModuleScript · ServerStorage
-- Mundo 2: Laboratorio Infectado
-- 3 terminales: 1 código + 1 verdadero/falso + 1 navegación de flujo
-- Monedas flotantes que dan +5s al timer y +50 puntos
-- Flecha guía al Puente
-- ---------------------------------------------------------------------------

local Players           = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")
local HttpService       = game:GetService("HttpService")

local AIScriptGenerator     = require(game.ServerStorage.AIScriptGenerator)
local TrueFalseQuizServer   = require(game.ServerStorage.TrueFalseQuizServer)
local ConditionalGateServer = require(game.ServerStorage.ConditionalGateServer)
local CoinsManager          = require(game.ServerStorage.CoinsManager)
local WorldManager          = require(game.ServerStorage.WorldManager)

-- -- RemoteEvents ------------------------------------------------------------
local function evt(name)
	if not ReplicatedStorage:FindFirstChild(name) then
		Instance.new("RemoteEvent", ReplicatedStorage).Name = name
	end
	return ReplicatedStorage[name]
end

local ShowChallengeEvent  = evt("ShowChallengeEvent")
local World2StatusEvent   = evt("World2StatusEvent")
local GasWarningEvent     = evt("GasWarningEvent")
local UpdateCompassEvent  = evt("UpdateCompass")
local TimerBonusEvent     = evt("TimerBonus")   -- server ? client: mostrar +5s flotante
local GasTimerEvent       = evt("GasTimerEvent") -- server ? client: countdown de gas
local PromptTriggeredEvent = evt("PromptTriggeredEvent")

-- -- Configuración ------------------------------------------------------------
-- Terminal1 = código, Terminal2 = verdadero/falso, Terminal3 = navegación de flujo
local CODE_TERMINAL_NAME    = "Terminal1"
local TRUEFALSE_TERMINAL_NAME = "Terminal2"
local GATE_TERMINAL_NAME    = "Terminal3"
local GAS_ZONE_NAMES       = { "GasZone_1", "GasZone_2", "GasZone_3", "GasZone_4", "GasZone_5", "GasZone_6" }
local DOOR_NAME            = "PuertaMundo3"
local WORLD2_FOLDER        = "Mundo2"
local BRIDGE_TARGET_NAME   = "PuertaMundo3"

	local GAS_INTERVAL  = 30
	local GAS_FILL_TIME = 60

	-- Callback para terminar la sesión cuando el gas mata al jugador
	local onGasDeathCallback = nil

local playerStates = {}

-- -- Guardar CFrames originales de puertas para poder restaurarlas ----------
local originalDoorCFrames: {[string]: CFrame} = {}
local function saveDoorCFrames()
	local world2 = workspace:FindFirstChild(WORLD2_FOLDER)
	if world2 then
		local door = world2:FindFirstChild(DOOR_NAME, true)
		if door then
			if door:IsA("BasePart") then
				originalDoorCFrames["PuertaMundo3"] = door.CFrame
			elseif door:IsA("Model") then
				for _, part in ipairs(door:GetDescendants()) do
					if part:IsA("BasePart") then
						originalDoorCFrames["PuertaMundo3_" .. part.Name] = part.CFrame
					end
				end
			end
		end
	end
	local lab = workspace:FindFirstChild("LaboratorioInfectado")
	if lab then
		local exitDoor = lab:FindFirstChild("ExitDoor")
		if exitDoor and exitDoor:IsA("BasePart") then
			originalDoorCFrames["ExitDoor"] = exitDoor.CFrame
		end
	end
end
task.defer(saveDoorCFrames)

local CONCEPTS_W2 = {
	{ concept = "condicionales if-else en Python",
		hint    = "Un if evalúa una condición booleana. El bloque else se ejecuta cuando la condición es falsa. Recuerda los dos puntos ':' al final de cada rama." },
	{ concept = "bucle while en Python",
		hint    = "El while repite el bloque mientras la condición sea True. Asegúrate de que la condición eventualmente se vuelva False para no crear un bucle infinito." },
	{ concept = "bucle for con range en Python",
		hint    = "range(n) genera números del 0 al n-1. range(a,b) genera del a al b-1. El for itera sobre cada elemento de la secuencia." },
	{ concept = "operadores de comparación en Python",
		hint    = "== compara igualdad (no confundir con =). != es distinto. >= mayor o igual. El resultado siempre es True o False." },
	{ concept = "break y continue en bucles Python",
		hint    = "break termina el bucle completamente. continue salta a la siguiente iteración sin ejecutar el resto del bloque." },
	{ concept = "elif en cadenas de condiciones Python",
		hint    = "elif permite encadenar múltiples condiciones. Python evalúa de arriba a abajo y ejecuta el primer bloque cuya condición sea True." },
	{ concept = "bucle for con listas en Python",
		hint    = "Se puede iterar directamente sobre una lista con for: 'for elemento in lista:'. Usa .append() para agregar elementos." },
	{ concept = "acumulación con bucle for en Python",
		hint    = "Para acumular un total, declara una variable antes del bucle y sumale dentro de cada iteración: 'total = 0' luego 'for i in range(n): total += i'." },
	{ concept = "bucle while con contador en Python",
		hint    = "Un bucle while necesita una variable contador que cambie en cada iteración. Inicializa antes del bucle y modifica dentro: 'i = 0' luego 'while i < n: ... i += 1'." },
}

local World2Manager = {}

-- -----------------------------------------------------------------------------
-- Generar reto
-- -----------------------------------------------------------------------------
	-- Tiempo máximo de espera a Gemini antes de usar fallback (segundos)
	local AI_TIMEOUT = 8

	local function generateChallengeForTerminal()
		local entry = CONCEPTS_W2[math.random(1, #CONCEPTS_W2)]
		local result = nil
		local done   = false

		-- Llamada a Gemini en un hilo paralelo
		task.spawn(function()
			local ok, challenge = pcall(function()
				return AIScriptGenerator.GenerateScript(entry.concept)
			end)
			if ok and challenge and challenge.code then
				local function stripComments(str)
					return str:gsub("(^|\n)[%s]*#[^\n]*", "")
				end
				challenge.code     = stripComments(challenge.code):gsub("^\n+", "")
				challenge.expected = stripComments(challenge.expected or ""):gsub("^\n+", "")
				challenge.hint     = entry.hint
				challenge.concept  = entry.concept
				result = challenge
			end
			done = true
		end)

		-- Esperar hasta AI_TIMEOUT segundos
		local elapsed = 0
		while not done and elapsed < AI_TIMEOUT do
			task.wait(0.1)
			elapsed = elapsed + 0.1
		end

		-- Si Gemini respondió a tiempo, usar su reto
		if result then
			print("[World2] Reto generado por Gemini para concepto: " .. entry.concept)
			return result
		end

		-- Fallback solo si Gemini falló o tardó demasiado
		warn("[World2] Gemini tardó o falló — usando reto de fallback")
		local pool = {
			{ code = "x = 10\nif x = 10:\n    print('diez')",
			  expected = "x = 10\nif x == 10:\n    print('diez')" },
			{ code = "while x < 5:\n    x += 1\nprint('fin')",
			  expected = "x = 0\nwhile x < 5:\n    x += 1\nprint('fin')" },
			{ code = "for i in range(1, 5):\nprint(i)",
			  expected = "for i in range(1, 5):\n    print(i)" },
			{ code = "nombre = 'Casandra'\nprint(nombre.lower)",
			  expected = "nombre = 'Casandra'\nprint(nombre.lower())" },
			{ code = "total = 0\nfor i in range(5)\n    total += i\nprint(total)",
			  expected = "total = 0\nfor i in range(5):\n    total += i\nprint(total)" },
			{ code = "i = 1\nwhile i <= 3\n    print(i)\n    i += 1",
			  expected = "i = 1\nwhile i <= 3:\n    print(i)\n    i += 1" },
		}
		local pick = pool[math.random(#pool)]
		return {
			code     = pick.code,
			expected = pick.expected,
			hint     = entry.hint,
			concept  = entry.concept,
		}
	end

-- -----------------------------------------------------------------------------
-- Visuales
-- -----------------------------------------------------------------------------
local function activateGasZone(zoneName, gasLevel)
	local world2 = workspace:FindFirstChild(WORLD2_FOLDER)
	if not world2 then return end
	local zone = world2:FindFirstChild(zoneName, true)
	if not zone then return end

	-- Keep GasZone Parts invisible (transparency=1), only control particles
	if zone:IsA("BasePart") then
		zone.Transparency = 1
	end

	-- Activate matching ParticleEmitters in LaboratorioInfectado
	local fogIndex = zoneName:match("%d+")
	if fogIndex then
		local lab = workspace:FindFirstChild("LaboratorioInfectado")
		local fogPart = lab and lab:FindFirstChild("GasFog_" .. fogIndex)
		if fogPart then
			-- Control smoke emitter
			local smoke = fogPart:FindFirstChild("GasSmoke")
			if smoke then
				smoke.Rate = gasLevel * 25
				smoke.Enabled = (gasLevel > 0.1)
			end
			-- Control spark emitter (fewer sparks than smoke)
			local sparks = fogPart:FindFirstChild("GasSparks")
			if sparks then
				sparks.Rate = gasLevel * 5
				sparks.Enabled = (gasLevel > 0.3)
			end
		end
	end
end

local function updateTerminalVisual(terminalName, repaired)
	local world2 = workspace:FindFirstChild(WORLD2_FOLDER)
	if not world2 then return end
	local terminal = world2:FindFirstChild(terminalName, true)
	if not terminal then return end

	local screen = terminal:FindFirstChild("Pantalla") or terminal:FindFirstChildOfClass("BasePart")
	if screen and screen:IsA("BasePart") then
		local targetColor = repaired
			and Color3.fromRGB(0, 200, 80)
			or  Color3.fromRGB(200, 20, 20)

		TweenService:Create(screen, TweenInfo.new(0.5), {
			Color = targetColor
		}):Play()

		local gui = screen:FindFirstChildOfClass("SurfaceGui")
		if gui then
			local statusLabel = gui:FindFirstChild("StatusLabel")
			if statusLabel then
				statusLabel.Text       = repaired and "SISTEMA REPARADO" or "SISTEMA INFECTADO"
				statusLabel.TextColor3 = repaired
					and Color3.fromRGB(0, 255, 100)
					or  Color3.fromRGB(255, 60, 60)
			end
		end
	end

	local prompt = terminal:FindFirstChildOfClass("ProximityPrompt", true)
	if prompt then prompt.Enabled = not repaired end
end

-- -----------------------------------------------------------------------------
-- Obtener posición mundo del siguiente objetivo para la brújula
-- -----------------------------------------------------------------------------
local function getNextTargetPosition(player)
	local s = playerStates[player.UserId]

	local world2 = workspace:FindFirstChild(WORLD2_FOLDER)
	if not world2 then return nil end

	-- Si el jugador completó las 3 terminales, apuntar al inicio del puente flotante
	if s and s.codeRepaired and s.quizRepaired and s.gateRepaired then
		local puenteDatos = workspace:FindFirstChild("PuenteDatos")
		local bridgeStart = puenteDatos and puenteDatos:FindFirstChild("PlataformaInicio")
		if bridgeStart then
			return bridgeStart.Position
		end
		-- Fallback si no se encuentra PlataformaInicio
		return Vector3.new(230, 51, 20)
	end

	-- Si no hay estado activo, no mostrar brújula
	if not s or not s.active then return nil end

	-- Si falta el terminal de código
	if not s.codeRepaired then
		local t = world2:FindFirstChild(CODE_TERMINAL_NAME, true)
		if t then
			local part = t:IsA("BasePart") and t or t:FindFirstChildOfClass("BasePart")
			if part then return part.Position end
		end
	end

	-- Si falta el terminal de verdadero/falso
	if not s.quizRepaired then
		local t = world2:FindFirstChild(TRUEFALSE_TERMINAL_NAME, true)
		if t then
			local part = t:IsA("BasePart") and t or t:FindFirstChildOfClass("BasePart")
			if part then return part.Position end
		end
	end

	-- Si falta el terminal de navegación de flujo
	if not s.gateRepaired then
		local t = world2:FindFirstChild(GATE_TERMINAL_NAME, true)
		if t then
			local part = t:IsA("BasePart") and t or t:FindFirstChildOfClass("BasePart")
			if part then return part.Position end
		end
	end

	-- Si todo está reparado pero no quedó claro, apuntar al puente
	local bridgeTarget = workspace:FindFirstChild(BRIDGE_TARGET_NAME, true)
	if bridgeTarget then
		local part = bridgeTarget:IsA("BasePart") and bridgeTarget or bridgeTarget:FindFirstChildOfClass("BasePart")
		if part then return part.Position end
	end

	return nil
end

local function updateCompass(player)
	local target = getNextTargetPosition(player)
	UpdateCompassEvent:FireClient(player, { target = target })
end

-- -----------------------------------------------------------------------------
-- Callback de monedas: aplicar bonus de tiempo y puntos
-- -----------------------------------------------------------------------------
local function onCoinCollected(player, timeBonus, pointsBonus)
	local s = playerStates[player.UserId]
	if not s then return end

	-- +5s al timer de gas (solo si el gas sigue activo)
	if s.active then
		s.gasTimeShift = (s.gasTimeShift or 0) + timeBonus
	end

	-- +50 puntos (siempre, incluso después de completar)
	s.points = s.points + pointsBonus

	-- Notificar al cliente
	TimerBonusEvent:FireClient(player, {
		timeBonus   = timeBonus,
		pointsBonus = pointsBonus,
		points      = s.points,
	})
end

-- Registrar callback al cargar
CoinsManager.RegisterBonusCallback(2, onCoinCollected)

-- -----------------------------------------------------------------------------
-- Iniciar Mundo 2
-- -----------------------------------------------------------------------------
function World2Manager.StartForPlayer(player, difficulty, onComplete)
	print("[World2] Iniciando para " .. player.Name)

	local challenges = {}
	challenges[1] = generateChallengeForTerminal()

	playerStates[player.UserId] = {
		active          = true,
		difficulty      = difficulty or 1,
		codeRepaired    = false,
		quizRepaired    = false,
		gateRepaired    = false,
		currentTerminal = nil,
		challenges      = challenges,
		points          = 0,
		gasLevel        = 0,
		gasThread       = nil,
		gasTimeShift    = 0,
		lastStudentCode = "",
		onComplete      = onComplete,
	}
	local s = playerStates[player.UserId]

	-- Notificar cliente
	World2StatusEvent:FireClient(player, {
		type           = "start",
		totalTerminals = 3,
		repaired       = 0,
	})

	updateTerminalVisual(CODE_TERMINAL_NAME, false)
	updateTerminalVisual(TRUEFALSE_TERMINAL_NAME, false)
	updateTerminalVisual(GATE_TERMINAL_NAME, false)

	-- Spawn monedas compartidas (posiciones aleatorias en el lab)
	CoinsManager.SpawnCoinsInWorld(2, CoinsManager.DEFAULT_POSITIONS[2])
	CoinsManager.StartPeriodicSpawn(2)

	-- No activar brújula aquí: solo se muestra al completar el nivel

	-- Gas progresivo (ahora tiene en cuenta gasTimeShift)
	s.gasThread = task.spawn(function()
		local shifted = 0
		-- Pre-gas countdown (GAS_INTERVAL seconds before gas starts)
		local safeRemaining = GAS_INTERVAL
		while safeRemaining > 0 and s.active do
			if s.gasTimeShift > shifted then
				safeRemaining = safeRemaining + (s.gasTimeShift - shifted)
				shifted = s.gasTimeShift
			end
			GasTimerEvent:FireClient(player, { phase = "safe", remaining = math.ceil(safeRemaining), total = GAS_INTERVAL })
			task.wait(1)
			safeRemaining = safeRemaining - 1
		end
		if not s.active then return end

		GasWarningEvent:FireClient(player, { warning = true })

		local elapsed = 0
		while elapsed < GAS_FILL_TIME and s.active do
			task.wait(1)
			-- Si ganó tiempo con monedas, "retroceder" el elapsed
			if s.gasTimeShift > shifted then
				elapsed = math.max(0, elapsed - (s.gasTimeShift - shifted))
				shifted = s.gasTimeShift
			end
			elapsed = elapsed + 1
			s.gasLevel = math.min(1, elapsed / GAS_FILL_TIME)

			local remaining = math.max(0, GAS_FILL_TIME - elapsed)
			GasTimerEvent:FireClient(player, {
				phase = "gas",
				remaining = remaining,
				total = GAS_FILL_TIME,
				level = s.gasLevel,
			})

			if elapsed >= 10 then
				activateGasZone(GAS_ZONE_NAMES[1], 0.5)
				if elapsed == 10 then
					local Transitions = _G.Transitions
					if Transitions and Transitions.ShowNarrative then
						Transitions.ShowNarrative(player, 2, "gas_warning")
					end
				end
			end
			if elapsed >= 25 then activateGasZone(GAS_ZONE_NAMES[2], 0.5) end
			if elapsed >= 40 then activateGasZone(GAS_ZONE_NAMES[3], 0.5) end

			if elapsed >= 50 then
				GasWarningEvent:FireClient(player, { critical = true, level = s.gasLevel })
				local char = player.Character
				if char then
					local hum = char:FindFirstChildOfClass("Humanoid")
					if hum then hum.Health = math.max(0, hum.Health - 4) end
				end
			end
		end

		if s.active and elapsed >= GAS_FILL_TIME then
			GasWarningEvent:FireClient(player, { maxGas = true })
			-- Congelar al jugador visualmente sin matarlo (evita respawn duplicado)
			local char = player.Character
			if char then
				local hum = char:FindFirstChildOfClass("Humanoid")
				if hum then
					hum.WalkSpeed = 0
					hum.JumpPower = 0
				end
			end
			-- Terminar sesión directamente
			s.active = false
			if onGasDeathCallback then
				onGasDeathCallback(player)
			end
		end
	end)
end

-- -----------------------------------------------------------------------------
-- Interacción con terminal
-- -----------------------------------------------------------------------------
function World2Manager.OnTerminalInteract(player, terminalName)
	local s = playerStates[player.UserId]
	if not s or not s.active then return end

	-- Terminal de navegación de flujo (T3)
	if terminalName == GATE_TERMINAL_NAME then
		if s.gateRepaired then return end
		ConditionalGateServer.StartForPlayer(player, 2, function(isCorrect)
			if isCorrect then
				s.gateRepaired = true
				s.points = s.points + 150
				updateTerminalVisual(GATE_TERMINAL_NAME, true)
				World2Manager._checkCompletion(player)
			end
		end)
		return
	end

	-- Terminal de verdadero/falso (T2)
	if terminalName == TRUEFALSE_TERMINAL_NAME then
		if s.quizRepaired then return end
		TrueFalseQuizServer.StartForPlayer(player, 2, function(isCorrect)
			if isCorrect then
				s.quizRepaired = true
				s.points = s.points + 150
				updateTerminalVisual(TRUEFALSE_TERMINAL_NAME, true)
				World2Manager._checkCompletion(player)
			end
		end)
		return
	end

	-- Terminal de código (T1)
	if terminalName == CODE_TERMINAL_NAME then
		if s.codeRepaired then return end
		s.currentTerminal = 1
		local challenge = s.challenges[1]
		ShowChallengeEvent:FireClient(player, HttpService:JSONEncode(challenge))
		print("[World2] " .. player.Name .. " interactuó con " .. terminalName)
		return
	end
end

-- -----------------------------------------------------------------------------
-- Respuesta de terminal de código
-- -----------------------------------------------------------------------------
function World2Manager.OnTerminalAnswer(player, isCorrect)
	local s = playerStates[player.UserId]
	if not s or not s.active or not s.currentTerminal then return end

	s.currentTerminal = nil

	if isCorrect then
		s.codeRepaired = true
		s.points = s.points + 150
		updateTerminalVisual(CODE_TERMINAL_NAME, true)
		World2Manager._checkCompletion(player)
	else
		print("[World2] " .. player.Name .. " falló en " .. CODE_TERMINAL_NAME)
	end
end

-- -----------------------------------------------------------------------------
-- Verificar si completó los 3 terminales
-- -----------------------------------------------------------------------------
function World2Manager._checkCompletion(player)
	local s = playerStates[player.UserId]
	if not s then return end

	local total = 0
	if s.codeRepaired then total = total + 1 end
	if s.quizRepaired then total = total + 1 end
	if s.gateRepaired then total = total + 1 end

	World2StatusEvent:FireClient(player, {
		type           = "progress",
		totalTerminals = 3,
		repaired       = total,
		points         = s.points,
	})

	-- No actualizar brújula aquí: solo se activa al completar todo el nivel
	-- (CompleteWorld2 ya envía la brújula hacia el puente)

	if total >= 3 then
		World2Manager.CompleteWorld2(player)
	end
end

-- -----------------------------------------------------------------------------
-- Completar Mundo 2
-- -----------------------------------------------------------------------------
function World2Manager.CompleteWorld2(player)
	local s = playerStates[player.UserId]
	if not s then return end
	if s.completed then return end
	s.completed = true
	s.active = false

	if s.gasThread then
		task.cancel(s.gasThread)
		s.gasThread = nil
	end

	-- Parar gas pero mantener monedas activas para nuevos jugadores
	CoinsManager.StopPeriodicSpawn(2)
	CoinsManager.StartPeriodicSpawn(2)

	for _, name in ipairs(GAS_ZONE_NAMES) do activateGasZone(name, 0) end

	-- Abrir la puerta de salida y hacerla no colisionable
	local world2 = workspace:FindFirstChild(WORLD2_FOLDER)
	if world2 then
		local door = world2:FindFirstChild(DOOR_NAME, true)
		if door and door:IsA("BasePart") then
			door.CanCollide = false
			TweenService:Create(door, TweenInfo.new(1.5, Enum.EasingStyle.Quad), {
				CFrame = door.CFrame * CFrame.new(0, 10, 0),
				Transparency = 0.8,
			}):Play()
		elseif door and door:IsA("Model") then
			for _, part in ipairs(door:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CanCollide = false
					TweenService:Create(part, TweenInfo.new(1.5), {
						CFrame = part.CFrame * CFrame.new(0, 10, 0),
						Transparency = 0.8,
					}):Play()
				end
			end
		end
	end

	-- También abrir ExitDoor dentro de LaboratorioInfectado (segunda puerta que bloquea la salida)
	local lab = workspace:FindFirstChild("LaboratorioInfectado")
	if lab then
		local exitDoor = lab:FindFirstChild("ExitDoor")
		if exitDoor and exitDoor:IsA("BasePart") then
			exitDoor.CanCollide = false
			TweenService:Create(exitDoor, TweenInfo.new(1.5, Enum.EasingStyle.Quad), {
				CFrame = exitDoor.CFrame * CFrame.new(0, 10, 0),
				Transparency = 0.8,
			}):Play()
		end
	end

	-- Flecha direccional hacia el inicio del puente flotante
	local puenteDatos = workspace:FindFirstChild("PuenteDatos")
	local bridgeStart = puenteDatos and puenteDatos:FindFirstChild("PlataformaInicio")
	local bridgeTarget = bridgeStart and bridgeStart.Position
		or Vector3.new(230, 51, 20)  -- fallback: posición de PlataformaInicio
	UpdateCompassEvent:FireClient(player, {
		target = bridgeTarget,
		label = "PUENTE FLOTANTE",
	})

	World2StatusEvent:FireClient(player, {
		type    = "complete",
		points  = s.points,
		message = "¡Laboratorio despejado! Sigue la flecha hasta el puente.",
	})

	-- Mostrar narrativa de laboratorio despejado
	local Transitions = _G.Transitions
	if Transitions and Transitions.ShowNarrative then
		Transitions.ShowNarrative(player, 2, "complete")
	end

	print("[World2] " .. player.Name .. " completó el Laboratorio con " .. s.points .. " pts — flecha hacia puente activada")

	-- Marcar mundo 2 como completado en WorldManager para que NexusTrigger funcione
	WorldManager.CompleteWorld(player, 2)

	-- Re-send compass after a delay to ensure arrows stay visible after all events settle
	task.delay(1.5, function()
		if playerStates[player.UserId] == s then
			local puenteDatos = workspace:FindFirstChild("PuenteDatos")
			local bridgeStart = puenteDatos and puenteDatos:FindFirstChild("PlataformaInicio")
			local bridgeTarget = bridgeStart and bridgeStart.Position
				or Vector3.new(230, 51, 20)
			UpdateCompassEvent:FireClient(player, {
				target = bridgeTarget,
				label = "PUENTE FLOTANTE",
			})
		end
	end)

	-- Sumar puntos sin transicionar automáticamente.
	if s.onComplete then s.onComplete(s.points) end

	-- El jugador camina hasta el puente y el NexusTrigger al final se encarga
	-- de iniciar la transición al Mundo 3.
end

-- -----------------------------------------------------------------------------
-- Termómetro y UV (igual que antes, pero solo para terminales de código)
-- -----------------------------------------------------------------------------
function World2Manager.GetCurrentHint(player)
	local s = playerStates[player.UserId]
	if not s or not s.currentTerminal then return nil end
	local ch = s.challenges[s.currentTerminal]
	return ch and ch.hint
end

function World2Manager.GetCurrentAnswer(player)
	local s = playerStates[player.UserId]
	if not s or not s.currentTerminal then return nil end
	local ch = s.challenges[s.currentTerminal]
	return ch and ch.expected
end

-- -----------------------------------------------------------------------------
-- Funciones para IA Tutora
-- -----------------------------------------------------------------------------
function World2Manager.SetLastStudentCode(player, code)
	local s = playerStates[player.UserId]
	if not s then return end
	s.lastStudentCode = code or ""
end

function World2Manager.GetLastStudentCode(player)
	local s = playerStates[player.UserId]
	if not s then return "" end
	return s.lastStudentCode or ""
end

function World2Manager.GetCurrentChallenge(player)
	local s = playerStates[player.UserId]
	if not s or not s.currentTerminal then return nil end
	return s.challenges[s.currentTerminal]
end

-- -----------------------------------------------------------------------------
-- Reset visual state of World 2 (doors, terminals) for a new game
-- -----------------------------------------------------------------------------
function World2Manager.ResetWorldVisuals()
	local world2 = workspace:FindFirstChild(WORLD2_FOLDER)
	if not world2 then return end

	-- Reset terminal visuals to "broken" state
	updateTerminalVisual(CODE_TERMINAL_NAME, false)
	updateTerminalVisual(TRUEFALSE_TERMINAL_NAME, false)
	updateTerminalVisual(GATE_TERMINAL_NAME, false)

	-- Re-enable proximity prompts on terminals
	for _, terminalName in ipairs({ CODE_TERMINAL_NAME, TRUEFALSE_TERMINAL_NAME, GATE_TERMINAL_NAME }) do
		local terminal = world2:FindFirstChild(terminalName, true)
		if terminal then
			local prompt = terminal:FindFirstChildOfClass("ProximityPrompt", true)
			if prompt then prompt.Enabled = true end
		end
	end

	-- Close and reset the door that opens when all terminals are completed
	local door = world2:FindFirstChild(DOOR_NAME, true)
	if door then
		if door:IsA("BasePart") then
			door.CanCollide = true
			door.Transparency = 0
			local savedCF = originalDoorCFrames["PuertaMundo3"]
			if savedCF then door.CFrame = savedCF end
		elseif door:IsA("Model") then
			for _, part in ipairs(door:GetDescendants()) do
				if part:IsA("BasePart") then
					part.CanCollide = true
					part.Transparency = 0
					local savedCF = originalDoorCFrames["PuertaMundo3_" .. part.Name]
					if savedCF then part.CFrame = savedCF end
				end
			end
		end
	end

	-- Also close and reset the Lab exit door
	local lab = workspace:FindFirstChild("LaboratorioInfectado")
	if lab then
		local exitDoor = lab:FindFirstChild("ExitDoor")
		if exitDoor and exitDoor:IsA("BasePart") then
			exitDoor.CanCollide = true
			exitDoor.Transparency = 0
			local savedCF = originalDoorCFrames["ExitDoor"]
			if savedCF then exitDoor.CFrame = savedCF end
		end
	end

	-- Clear world 2 coins
	CoinsManager.ClearCoinsInWorld(2)
	CoinsManager.StopPeriodicSpawn(2)

	-- Desactivar partículas de gas (visual reset)
	for _, zoneName in ipairs(GAS_ZONE_NAMES) do
		activateGasZone(zoneName, 0)
	end

	print("[World2] Visual state reset for new game")
end

-- -----------------------------------------------------------------------------
-- Limpiar
-- -----------------------------------------------------------------------------
function World2Manager.StopForPlayer(player)
	local s = playerStates[player.UserId]
	if not s then return end
	s.active = false
	if s.gasThread then
		pcall(function() task.cancel(s.gasThread) end)
		s.gasThread = nil
	end
	UpdateCompassEvent:FireClient(player, { target = nil })
	-- No limpiar monedas de todos — otros jugadores pueden seguir en Mundo 2
	-- Solo parar el spawn periódico si no quedan jugadores activos
	local otherActive = false
	for _, state in pairs(playerStates) do
		if state.active and state ~= s then
			otherActive = true
			break
		end
	end
	if not otherActive then
		CoinsManager.ClearCoinsInWorld(2)
		CoinsManager.StopPeriodicSpawn(2)
	end
	TrueFalseQuizServer.CancelForPlayer(player)
	ConditionalGateServer.CancelForPlayer(player)
	playerStates[player.UserId] = nil
end

-- -----------------------------------------------------------------------------
-- Callback de muerte por gas (inyectado desde MainGame)
-- -----------------------------------------------------------------------------
function World2Manager.SetOnGasDeath(callback)
	onGasDeathCallback = callback
end

-- -----------------------------------------------------------------------------
-- ProximityPrompts
-- -----------------------------------------------------------------------------
function World2Manager.SetupProximityPrompts()
	local world2 = workspace:FindFirstChild(WORLD2_FOLDER)
	if not world2 then
		warn("[World2] No se encontró '" .. WORLD2_FOLDER .. "' en Workspace")
		return
	end

	local allTerminals = {
		{ name = CODE_TERMINAL_NAME, action = "Reparar Código" },
		{ name = TRUEFALSE_TERMINAL_NAME, action = "Verificar Diagnóstico" },
		{ name = GATE_TERMINAL_NAME, action = "Navegar Flujo" },
	}

	for _, entry in ipairs(allTerminals) do
		local terminalName = entry.name
		local terminal = world2:FindFirstChild(terminalName, true)
		if terminal then
			local existing = terminal:FindFirstChildOfClass("ProximityPrompt", true)
			if not existing then
				local pp = Instance.new("ProximityPrompt")
				pp.ActionText = entry.action
				pp.ObjectText = terminalName
				pp.KeyboardKeyCode = Enum.KeyCode.E
				pp.MaxActivationDistance = 8
				pp.HoldDuration = 0
				pp.RequiresLineOfSight = false
				local root = terminal:IsA("Model") and
					(terminal.PrimaryPart or terminal:FindFirstChildOfClass("BasePart")) or
					terminal
				if root then pp.Parent = root end
			end

			local prompt = terminal:FindFirstChildOfClass("ProximityPrompt", true)
			if prompt then
				prompt.Triggered:Connect(function(player)
				PromptTriggeredEvent:FireClient(player)
				World2Manager.OnTerminalInteract(player, terminalName)
				end)
				print("[World2] ProximityPrompt configurado en " .. terminalName)
			end
		else
			warn("[World2] Terminal no encontrado: " .. terminalName)
		end
	end
end

return World2Manager