-- World3Manager.lua · ModuleScript · ServerStorage
-- Mundo 3: La Matriz del Virus (Núcleo)
-- 3 fragmentos: 1 código + 1 verdadero/falso + 1 navegación de flujo
-- Monedas flotantes (+5s countdown, +50 puntos)
-- Countdown de 180s
-- ---------------------------------------------------------------------------

local World3Manager = {}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService      = game:GetService("TweenService")
local HttpService       = game:GetService("HttpService")

local AIScriptGenerator     = require(game.ServerStorage.AIScriptGenerator)
local TrueFalseQuizServer   = require(game.ServerStorage.TrueFalseQuizServer)
local ConditionalGateServer = require(game.ServerStorage.ConditionalGateServer)
local CoinsManager          = require(game.ServerStorage.CoinsManager)

local function evt(name)
	if not ReplicatedStorage:FindFirstChild(name) then
		Instance.new("RemoteEvent", ReplicatedStorage).Name = name
	end
	return ReplicatedStorage[name]
end

local ShowChallengeEvent = evt("ShowChallengeEvent")
local World3StatusEvent  = evt("World3StatusEvent")
local VictoryEvent       = evt("VictoryEvent")
local CountdownEvent     = evt("CountdownEvent")
local UpdateCompassEvent = evt("UpdateCompass")
local TimerBonusEvent    = evt("TimerBonus")
local PromptTriggeredEvent = evt("PromptTriggeredEvent")

-- Fragment1 = código, Fragment2 = verdadero/falso, Fragment3 = navegación de flujo
local CODE_FRAGMENT_NAME  = "FragmentoVirus1"
local QUIZ_FRAGMENT_NAME  = "FragmentoVirus2"
local GATE_FRAGMENT_NAME  = "FragmentoVirus3"
local NUCLEUS_NAME        = "NucleoVirus"
local WORLD3_FOLDER       = "Mundo3"
local COUNTDOWN_TIME      = 180

local CONCEPTS_W3 = {
	{
		concept = "funciones con parametros y retorno en Python",
		hint    = "def nombre(param): define la funcion. return valor devuelve el resultado.",
	},
	{
		concept = "clases y objetos en Python",
		hint    = "class Nombre: define la clase. __init__(self) es el constructor. self referencia la instancia.",
	},
	{
		concept = "herencia de clases en Python",
		hint    = "class Hija(Padre): hereda de Padre. super().__init__() llama al constructor del padre.",
	},
}

local playerStates = {}

-- -----------------------------------------------------------------------------
-- Generar reto
-- -----------------------------------------------------------------------------
	local AI_TIMEOUT = 8

	local function generateChallenge(index)
		local entry = CONCEPTS_W3[index] or CONCEPTS_W3[math.random(1, #CONCEPTS_W3)]
		local result = nil
		local done   = false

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

		local elapsed = 0
		while not done and elapsed < AI_TIMEOUT do
			task.wait(0.1)
			elapsed = elapsed + 0.1
		end

		if result then
			print("[World3] Reto generado por Gemini para concepto: " .. entry.concept)
			return result
		end

		warn("[World3] Gemini tardó o falló — usando reto de fallback")
		local pool = {
			{ code = "def suma(a, b):\n    return a - b",
			  expected = "def suma(a, b):\n    return a + b" },
			{ code = "class Perro:\n    def __init(self):\n        pass",
			  expected = "class Perro:\n    def __init__(self):\n        pass" },
			{ code = "class Gato(Animal):\n    pass",
			  expected = "class Gato(Animal):\n    def __init__(self):\n        super().__init__()" },
			{ code = "def factorial(n):\n if n == 0:\n        return 1",
			  expected = "def factorial(n):\n    if n == 0:\n        return 1\n    return n * factorial(n-1)" },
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
-- Visual de fragmento
-- -----------------------------------------------------------------------------
local function updateFragmentVisual(fragmentName, destroyed)
	local world3 = workspace:FindFirstChild(WORLD3_FOLDER)
	if not world3 then return end
	local fragment = world3:FindFirstChild(fragmentName, true)
	if not fragment then return end

	local part = fragment:IsA("BasePart") and fragment or fragment:FindFirstChildOfClass("BasePart")
	if not part then return end

	if destroyed then
		TweenService:Create(part, TweenInfo.new(0.8), {
			Color        = Color3.fromRGB(0, 220, 80),
			Transparency = 0.7,
		}):Play()
		local prompt = fragment:FindFirstChildOfClass("ProximityPrompt", true)
		if prompt then prompt.Enabled = false end
	else
		task.spawn(function()
			local running = true
			task.delay(120, function() running = false end)
			while running do
				TweenService:Create(part, TweenInfo.new(0.8, Enum.EasingStyle.Sine), {
					Color = Color3.fromRGB(255, 20, 20)
				}):Play()
				task.wait(0.85)
				TweenService:Create(part, TweenInfo.new(0.8, Enum.EasingStyle.Sine), {
					Color = Color3.fromRGB(180, 0, 0)
				}):Play()
				task.wait(0.85)
			end
		end)
	end
end

-- -----------------------------------------------------------------------------
-- Brújula
-- -----------------------------------------------------------------------------
local function getNextTargetPosition(player)
	local s = playerStates[player.UserId]
	if not s or not s.active then return nil end

	local world3 = workspace:FindFirstChild(WORLD3_FOLDER)
	if not world3 then return nil end

	-- Si falta el fragmento de código
	if not s.codeDestroyed then
		local f = world3:FindFirstChild(CODE_FRAGMENT_NAME, true)
		if f then
			local part = f:IsA("BasePart") and f or f:FindFirstChildOfClass("BasePart")
			if part then return part.Position end
		end
	end

	-- Si falta el fragmento de verdadero/falso
	if not s.quizDestroyed then
		local f = world3:FindFirstChild(QUIZ_FRAGMENT_NAME, true)
		if f then
			local part = f:IsA("BasePart") and f or f:FindFirstChildOfClass("BasePart")
			if part then return part.Position end
		end
	end

	-- Si falta el fragmento de navegación de flujo
	if not s.gateDestroyed then
		local f = world3:FindFirstChild(GATE_FRAGMENT_NAME, true)
		if f then
			local part = f:IsA("BasePart") and f or f:FindFirstChildOfClass("BasePart")
			if part then return part.Position end
		end
	end

	-- Todos destruidos: apuntar al núcleo
	local nucleus = world3:FindFirstChild(NUCLEUS_NAME, true)
	if nucleus then
		local part = nucleus:IsA("BasePart") and nucleus or nucleus:FindFirstChildOfClass("BasePart")
		if part then return part.Position end
	end

	return nil
end

local function updateCompass(player)
	local target = getNextTargetPosition(player)
	UpdateCompassEvent:FireClient(player, { target = target })
end

-- -----------------------------------------------------------------------------
-- Callback de monedas
-- -----------------------------------------------------------------------------
local function onCoinCollected(player, timeBonus, pointsBonus)
	local s = playerStates[player.UserId]
	if not s or not s.active then return end

	-- +5s al countdown
	s.timeLeft = s.timeLeft + timeBonus

	-- +50 puntos
	s.points = s.points + pointsBonus

	-- Notificar cliente
	TimerBonusEvent:FireClient(player, {
		timeBonus   = timeBonus,
		pointsBonus = pointsBonus,
		points      = s.points,
	})

	-- Inmediatamente enviar el nuevo timer
	CountdownEvent:FireClient(player, s.timeLeft)
end

CoinsManager.RegisterBonusCallback(3, onCoinCollected)

-- -----------------------------------------------------------------------------
-- Iniciar Mundo 3
-- -----------------------------------------------------------------------------
function World3Manager.StartForPlayer(player, difficulty, onComplete)
	print("[World3] Iniciando para " .. player.Name)

	local challenge = generateChallenge(1)

	playerStates[player.UserId] = {
		active           = true,
		difficulty       = difficulty or 1,
		codeDestroyed    = false,
		quizDestroyed    = false,
		gateDestroyed    = false,
		currentFragment  = nil,
		challenge        = challenge,
		points           = 0,
		countdownThread  = nil,
		timeLeft         = COUNTDOWN_TIME,
		lastStudentCode  = "",
		onComplete       = onComplete,
	}
	local s = playerStates[player.UserId]

	updateFragmentVisual(CODE_FRAGMENT_NAME, false)
	updateFragmentVisual(QUIZ_FRAGMENT_NAME, false)
	updateFragmentVisual(GATE_FRAGMENT_NAME, false)

	CoinsManager.SpawnCoinsInWorld(3, CoinsManager.DEFAULT_POSITIONS[3])

	-- No activar brújula aquí: las flechas solo se muestran al desbloquear el siguiente nivel

	World3StatusEvent:FireClient(player, {
		type           = "start",
		totalFragments = 3,
		destroyed      = 0,
		timeLeft       = COUNTDOWN_TIME,
	})

	s.countdownThread = task.spawn(function()
		while s.timeLeft > 0 and s.active do
			task.wait(1)
			s.timeLeft = s.timeLeft - 1
			CountdownEvent:FireClient(player, s.timeLeft)
			if s.timeLeft == 60 then
				World3StatusEvent:FireClient(player, {
					type = "warning",
					message = "? 1 minuto para la propagación total del virus!",
				})
				local Transitions = _G.Transitions
				if Transitions and Transitions.ShowNarrative then
					Transitions.ShowNarrative(player, 3, "warning_60")
				end
			elseif s.timeLeft == 30 then
				World3StatusEvent:FireClient(player, {
					type = "warning",
					message = "?? 30 SEGUNDOS!",
				})
				local Transitions = _G.Transitions
				if Transitions and Transitions.ShowNarrative then
					Transitions.ShowNarrative(player, 3, "warning_30")
				end
			end
		end
		if s.active and s.timeLeft <= 0 then
			s.active = false
			CoinsManager.ClearCoinsInWorld(3)
			UpdateCompassEvent:FireClient(player, { target = nil })
			World3StatusEvent:FireClient(player, {
				type    = "defeat",
				message = "El virus se propagó. El sistema colapsó.",
			})
			if s.onComplete then s.onComplete(s.points, false) end
		end
	end)
end

-- -----------------------------------------------------------------------------
-- Interacción con fragmento
-- -----------------------------------------------------------------------------
function World3Manager.OnFragmentInteract(player, fragmentName)
	local s = playerStates[player.UserId]
	if not s or not s.active then return end

	-- Fragmento de navegación de flujo (F3)
	if fragmentName == GATE_FRAGMENT_NAME then
		if s.gateDestroyed then return end
		ConditionalGateServer.StartForPlayer(player, 3, function(isCorrect)
			if isCorrect then
				s.gateDestroyed = true
				s.points = s.points + 200
				updateFragmentVisual(GATE_FRAGMENT_NAME, true)
				World3Manager._checkCompletion(player)
			end
		end)
		return
	end

	-- Fragmento de verdadero/falso (F2)
	if fragmentName == QUIZ_FRAGMENT_NAME then
		if s.quizDestroyed then return end
		TrueFalseQuizServer.StartForPlayer(player, 3, function(isCorrect)
			if isCorrect then
				s.quizDestroyed = true
				s.points = s.points + 200
				updateFragmentVisual(QUIZ_FRAGMENT_NAME, true)
				World3Manager._checkCompletion(player)
			end
		end)
		return
	end

	-- Fragmento de código (F1)
	if fragmentName == CODE_FRAGMENT_NAME then
		if s.codeDestroyed then return end
		s.currentFragment = 1
		ShowChallengeEvent:FireClient(player, HttpService:JSONEncode(s.challenge))
		print("[World3] " .. player.Name .. " accedió a " .. fragmentName)
	end
end

-- -----------------------------------------------------------------------------
-- Respuesta de código
-- -----------------------------------------------------------------------------
function World3Manager.OnFragmentAnswer(player, isCorrect)
	local s = playerStates[player.UserId]
	if not s or not s.active or not s.currentFragment then return end

	s.currentFragment = nil

	if isCorrect then
		s.codeDestroyed = true
		s.points = s.points + 300
		updateFragmentVisual(CODE_FRAGMENT_NAME, true)
		World3Manager._checkCompletion(player)
	end
end

function World3Manager._checkCompletion(player)
	local s = playerStates[player.UserId]
	if not s then return end

	local total = 0
	if s.codeDestroyed then total = total + 1 end
	if s.quizDestroyed then total = total + 1 end
	if s.gateDestroyed then total = total + 1 end

	World3StatusEvent:FireClient(player, {
		type           = "progress",
		totalFragments = 3,
		destroyed      = total,
		points         = s.points,
		message        = "Fragmento " .. total .. "/3 neutralizado.",
	})

	-- No actualizar brújula aquí: solo se activa al desbloquear el siguiente nivel

	if total >= 3 then
		World3Manager.Victory(player)
	end
end

-- -----------------------------------------------------------------------------
-- Victoria
-- -----------------------------------------------------------------------------
function World3Manager.Victory(player)
	local s = playerStates[player.UserId]
	if not s then return end
	s.active = false

	if s.countdownThread then
		task.cancel(s.countdownThread)
		s.countdownThread = nil
	end

	CoinsManager.ClearCoinsInWorld(3)
	UpdateCompassEvent:FireClient(player, { target = nil })

	local timeBonus = s.timeLeft * 2
	local totalPoints = s.points + timeBonus

	VictoryEvent:FireClient(player, {
		points     = totalPoints,
		basePoints = s.points,
		timeBonus  = timeBonus,
		timeLeft   = s.timeLeft,
		message    = "LA CURA FUE INYECTADA. BUG-19 se desintegra linea a linea. Los sistemas del refugio vuelven a estar en linea. Eres el guardian que salvo lo que quedaba de la civilizacion.",
	})

	print("[World3] " .. player.Name .. " VICTORIA | pts=" .. totalPoints)
	task.wait(2)
	if s.onComplete then s.onComplete(totalPoints, true) end
end

-- -----------------------------------------------------------------------------
-- Termómetro / UV / IA Tutora
-- -----------------------------------------------------------------------------
function World3Manager.GetCurrentHint(player)
	local s = playerStates[player.UserId]
	if not s or not s.currentFragment then return nil end
	return s.challenge and s.challenge.hint
end

function World3Manager.GetCurrentAnswer(player)
	local s = playerStates[player.UserId]
	if not s or not s.currentFragment then return nil end
	return s.challenge and s.challenge.expected
end

function World3Manager.SetLastStudentCode(player, code)
	local s = playerStates[player.UserId]
	if not s then return end
	s.lastStudentCode = code or ""
end

function World3Manager.GetLastStudentCode(player)
	local s = playerStates[player.UserId]
	if not s then return "" end
	return s.lastStudentCode or ""
end

function World3Manager.GetCurrentChallenge(player)
	local s = playerStates[player.UserId]
	if not s or not s.currentFragment then return nil end
	return s.challenge
end

-- -----------------------------------------------------------------------------
-- ProximityPrompts
-- -----------------------------------------------------------------------------
function World3Manager.SetupProximityPrompts()
	local world3 = workspace:FindFirstChild(WORLD3_FOLDER)
	if not world3 then
		warn("[World3] No se encontró '" .. WORLD3_FOLDER .. "'")
		return
	end

	local allFragments = {
		{ name = CODE_FRAGMENT_NAME, action = "Analizar Código" },
		{ name = QUIZ_FRAGMENT_NAME, action = "Verificar Diagnóstico" },
		{ name = GATE_FRAGMENT_NAME, action = "Navegar Flujo" },
	}

	for _, entry in ipairs(allFragments) do
		local fragmentName = entry.name
		local fragment = world3:FindFirstChild(fragmentName, true)
		if fragment then
			local root = fragment:IsA("BasePart") and fragment or
				(fragment:IsA("Model") and (fragment.PrimaryPart or fragment:FindFirstChildOfClass("BasePart")))

			if root then
				local existing = fragment:FindFirstChildOfClass("ProximityPrompt", true)
				if not existing then
					local pp = Instance.new("ProximityPrompt")
					pp.ActionText = entry.action
					pp.ObjectText = "Núcleo del Virus"
					pp.KeyboardKeyCode = Enum.KeyCode.E
					pp.MaxActivationDistance = 10
					pp.HoldDuration = 0.5
					pp.RequiresLineOfSight = false
					pp.Parent = root
				end

				local prompt = fragment:FindFirstChildOfClass("ProximityPrompt", true)
				if prompt then
					local capturedName = fragmentName
					prompt.Triggered:Connect(function(triggerPlayer)
					PromptTriggeredEvent:FireClient(triggerPlayer)
					World3Manager.OnFragmentInteract(triggerPlayer, capturedName)
					end)
					print("[World3] ProximityPrompt en " .. fragmentName)
				end
			end
		else
			warn("[World3] Fragmento no encontrado: " .. fragmentName)
		end
	end
end

function World3Manager.StopForPlayer(player)
	local s = playerStates[player.UserId]
	if not s then return end
	s.active = false
	if s.countdownThread then
		pcall(function() task.cancel(s.countdownThread) end)
		s.countdownThread = nil
	end
	UpdateCompassEvent:FireClient(player, { target = nil })
	CoinsManager.ClearCoinsInWorld(3)
	TrueFalseQuizServer.CancelForPlayer(player)
	ConditionalGateServer.CancelForPlayer(player)
	playerStates[player.UserId] = nil
end

-- -----------------------------------------------------------------------------
-- Reset visual state of World 3 for a new game
-- -----------------------------------------------------------------------------
function World3Manager.ResetWorldVisuals()
	local world3 = workspace:FindFirstChild(WORLD3_FOLDER)
	if not world3 then return end

	-- Reset fragment visuals to "active virus" state
	for _, fragmentName in ipairs({ CODE_FRAGMENT_NAME, QUIZ_FRAGMENT_NAME, GATE_FRAGMENT_NAME }) do
		local fragment = world3:FindFirstChild(fragmentName, true)
		if fragment then
			local part = fragment:IsA("BasePart") and fragment or fragment:FindFirstChildOfClass("BasePart")
			if part then
				part.Transparency = 0
				part.Color = Color3.fromRGB(255, 20, 20)
			end
			local prompt = fragment:FindFirstChildOfClass("ProximityPrompt", true)
			if prompt then prompt.Enabled = true end
		end
	end

	-- Clear world 3 coins
	CoinsManager.ClearCoinsInWorld(3)

	print("[World3] Visual state reset for new game")
end

return World3Manager