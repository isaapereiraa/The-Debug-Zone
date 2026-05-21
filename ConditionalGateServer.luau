--!strict
-- ConditionalGateServer.luau · ModuleScript · ServerStorage
-- Mini-juego "Navegación de Flujo": el jugador debe elegir la rama correcta
-- de un condicional simulado, combinando pensamiento lógico con movimiento físico
-- ---------------------------------------------------------------------------

type GateChallenge = {
	code: string,
	variables: {[string]: any},
	correctBranch: string,
	options: {[string]: string},
	explanation: string,
}

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService       = game:GetService("HttpService")

local ConditionalGate_W3 = require(game.ServerStorage.ConditionalGate_W3)
local Config             = require(game.ServerStorage.Config)

local function evt(name: string): RemoteEvent
	local event = ReplicatedStorage:FindFirstChild(name)
	if not event then
		event = Instance.new("RemoteEvent")
		event.Name = name
		event.Parent = ReplicatedStorage
	end
	return event :: RemoteEvent
end

local ShowConditionalGateEvent = evt("ShowConditionalGate")
local ConditionalGateChoiceEvent = evt("ConditionalGateChoice")

-- Retos de condicionales con ramas if/else
-- El jugador debe identificar qué rama se ejecuta dado un valor
local GATE_CHALLENGES = {
	{
		code = "x = 7\nif x > 5:\n    resultado = 'ALTO'\nelse:\n    resultado = 'BAJO'",
		variables = { x = 7 },
		correctBranch = "if",
		options = {
			ifLabel = "ALTO",
			elseLabel = "BAJO",
		},
		explanation = "x=7 es mayor que 5, entra al if.",
	},
	{
		code = "edad = 15\nif edad >= 18:\n    acceso = 'PERMITIDO'\nelse:\n    acceso = 'DENEGADO'",
		variables = { edad = 15 },
		correctBranch = "else",
		options = {
			ifLabel = "PERMITIDO",
			elseLabel = "DENEGADO",
		},
		explanation = "15 no es >= 18, entra al else.",
	},
	{
		code = "nota = 85\nif nota >= 90:\n    grado = 'A'\nelif nota >= 80:\n    grado = 'B'\nelse:\n    grado = 'C'",
		variables = { nota = 85 },
		correctBranch = "elif1",
		options = {
			ifLabel = "A (nota>=90)",
			elif1Label = "B (nota>=80)",
			elseLabel = "C",
		},
		explanation = "85 no >= 90, pero 85 >= 80, entra al primer elif.",
	},
	{
		code = "temp = -5\nif temp > 30:\n    estado = 'CALOR'\nelif temp > 0:\n    estado = 'FRIO'\nelse:\n    estado = 'CONGELADO'",
		variables = { temp = -5 },
		correctBranch = "else",
		options = {
			ifLabel = "CALOR (temp>30)",
			elif1Label = "FRIO (temp>0)",
			elseLabel = "CONGELADO",
		},
		explanation = "-5 no > 30, no > 0, entra al else.",
	},
	{
		code = "activo = True\nif not activo:\n    estado = 'OFFLINE'\nelse:\n    estado = 'ONLINE'",
		variables = { activo = "True" },
		correctBranch = "else",
		options = {
			ifLabel = "OFFLINE (not True)",
			elseLabel = "ONLINE",
		},
		explanation = "not True = False, no entra al if, va al else.",
	},
	{
		code = "x = 10\nif x > 5 and x < 8:\n    rango = 'MEDIO'\nelse:\n    rango = 'FUERA'",
		variables = { x = 10 },
		correctBranch = "else",
		options = {
			ifLabel = "MEDIO (5<x<8)",
			elseLabel = "FUERA",
		},
		explanation = "10>5 es True pero 10<8 es False, and da False, va al else.",
	},
	{
		code = "puntos = 100\nif puntos >= 100:\n    nivel = 'EXPERTO'\nelif puntos >= 50:\n    nivel = 'AVANZADO'\nelse:\n    nivel = 'PRINCIPIANTE'",
		variables = { puntos = 100 },
		correctBranch = "if",
		options = {
			ifLabel = "EXPERTO (>=100)",
			elif1Label = "AVANZADO (>=50)",
			elseLabel = "PRINCIPIANTE",
		},
		explanation = "100 >= 100, entra al if directo.",
	},
	{
		code = "es_admin = False\nif es_admin or es_mod:\n    acceso = 'TOTAL'\nelse:\n    acceso = 'LIMITADO'",
		variables = { es_admin = "False", es_mod = "False" },
		correctBranch = "else",
		options = {
			ifLabel = "TOTAL (admin or mod)",
			elseLabel = "LIMITADO",
		},
		explanation = "False or False = False, va al else.",
	},
}

local WORLD_CHALLENGES: {[number]: {GateChallenge} } = {
	[2] = GATE_CHALLENGES,
	[3] = ConditionalGate_W3.CHALLENGES :: {GateChallenge},
}

local activeGates: {[number]: {
	active: boolean,
	challenges: {GateChallenge},
	currentIndex: number,
	correctCount: number,
	totalRounds: number,
	onComplete: ((boolean) -> ())?,
}} = {}

local ROUNDS_PER_GAME = 3

-- -----------------------------------------------------------------------------
-- Generar retos condicionales usando IA (con fallback estático)
-- -----------------------------------------------------------------------------
local cachedAIChallenges: {[number]: {GateChallenge}} = {}

local AI_CONCEPTS = {
	[2] = "condicionales if, else, elif, operadores de comparación y lógicos en Python",
	[3] = "funciones, clases, herencia y programación orientada a objetos en Python",
}

local function generateAIChallenges(worldId: number): {GateChallenge}?
	local concept = AI_CONCEPTS[worldId] or AI_CONCEPTS[2]

	local body = {
		model    = "gpt-4o-mini",
		messages = {
			{
				role    = "system",
				content = "Eres un profesor de Python. Genera retos de navegación de flujo condicional."
			},
			{
				role    = "user",
				content = string.format(
					'Devuelve SOLO un JSON array con %d objetos. Cada objeto tiene: '
					.. '"code" (código Python con condicional if/elif/else), '
					.. '"variables" (dict con nombres y valores), '
					.. '"correctBranch" (string: "if", "elif1", o "else"), '
					.. '"options" (dict con ifLabel, elif1Label?, elseLabel), '
					.. '"explanation" (string). '
					.. 'Tema: %s. Mezcla verdaderas y falsas. Escapa comillas con \\\".',
					ROUNDS_PER_GAME, concept
				)
			},
		},
		max_tokens  = 400,
		temperature = 0.4,
	}

	local headers: {[string]: string} = {
		["Content-Type"]  = "application/json",
		["Authorization"] = "Bearer " .. Config.OPENAI_KEY,
	}

	local success, response = pcall(function()
		return HttpService:RequestAsync({
			Url = "https://api.openai.com/v1/chat/completions",
			Method = "POST",
			Headers = headers,
			Body = HttpService:JSONEncode(body),
		})
	end)

	if not success then
		warn("[ConditionalGate] Error de conexión con OpenAI:", response)
		return nil
	end

	if not response.Success then
		warn("[ConditionalGate] OpenAI respondió con HTTP", response.StatusCode, ":", response.Body)
		return nil
	end

	local data = HttpService:JSONDecode(response.Body)
	local content = ""

	if data.choices and data.choices[1] and data.choices[1].message then
			content = data.choices[1].message.content or ""
	end

	if content == "" then
		warn("[ConditionalGateServer] OpenAI devolvió respuesta vacía o inesperada:", response.Body)
		return nil
	end

	content = content:match("%[.-%]") or content:match("%[.*%]") or ""
	if content == "" then return nil end

	local ok, challenges = pcall(function()
		return HttpService:JSONDecode(content)
	end)

	if not ok or type(challenges) ~= "table" or #challenges < 2 then
		warn("[ConditionalGate] No se pudo parsear retos IA")
		return nil
	end

	-- Validar cada reto
	local valid: {GateChallenge} = {}
	for _, ch in ipairs(challenges :: {any}) do
		if type(ch.code) == "string" and type(ch.correctBranch) == "string"
			and type(ch.options) == "table" and type(ch.explanation) == "string" then
			-- Asegurar que variables existe
			if type(ch.variables) ~= "table" then
				ch.variables = {}
			end
			table.insert(valid, ch :: GateChallenge)
		end
	end

	return #valid >= 2 and valid or nil
end

local ConditionalGateServer = {}

function ConditionalGateServer.StartForPlayer(player: Player, worldId: number, onComplete: (boolean) -> ())
	-- Usar retos IA cacheados si existen; si no, fallback inmediato + generar en fondo
	local selected: {GateChallenge} = {}

	if cachedAIChallenges[worldId] and #cachedAIChallenges[worldId] >= ROUNDS_PER_GAME then
		for i, ch in ipairs(cachedAIChallenges[worldId]) do
			if i <= ROUNDS_PER_GAME then
				table.insert(selected, ch)
			end
		end
		print("[ConditionalGate] Usando retos IA cacheados para mundo " .. worldId)
	else
		-- Si no hay cache, usar fallback inmediato y generar en segundo plano
		local challengeBank = WORLD_CHALLENGES[worldId] or GATE_CHALLENGES
		local shuffled: {GateChallenge} = {}
		for i, c in ipairs(challengeBank) do
			table.insert(shuffled, c)
		end
		for i = #shuffled, 2, -1 do
			local j = math.random(i)
			shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
		end
		for i = 1, math.min(ROUNDS_PER_GAME, #shuffled) do
			table.insert(selected, shuffled[i])
		end
		print("[ConditionalGate] Usando fallback para mundo " .. worldId)

		-- Generar IA en segundo plano para la próxima vez
		if not cachedAIChallenges[worldId] then
			task.spawn(function()
				local aiChallenges = generateAIChallenges(worldId)
				if aiChallenges then
					cachedAIChallenges[worldId] = aiChallenges
					print("[ConditionalGate] Retos IA cacheados para mundo " .. worldId)
				end
			end)
		end
	end

	activeGates[player.UserId] = {
		active = true,
		challenges = selected,
		currentIndex = 1,
		correctCount = 0,
		totalRounds = #selected,
		onComplete = onComplete,
	}

	-- Enviar primer reto
	local gate = activeGates[player.UserId]
	local ch = gate.challenges[1]

	ShowConditionalGateEvent:FireClient(player, {
		worldId = worldId,
		round = 1,
		totalRounds = gate.totalRounds,
		code = ch.code,
		variables = ch.variables,
		options = ch.options,
	})

	print("[ConditionalGate] Iniciado para " .. player.Name .. " con " .. #selected .. " rondas")
end

-- Cliente envía la rama elegida
ConditionalGateChoiceEvent.OnServerEvent:Connect(function(player: Player, chosenBranch: string)
	local gate = activeGates[player.UserId]
	if not gate or not gate.active then return end

	local idx = gate.currentIndex
	local ch = gate.challenges[idx]
	if not ch then return end

	local isCorrect = (chosenBranch == ch.correctBranch)

	if isCorrect then
		gate.correctCount += 1
	end

	-- Avanzar
	gate.currentIndex += 1

	if gate.currentIndex > gate.totalRounds then
		-- Juego terminado
		gate.active = false
		local passed = gate.correctCount >= math.ceil(gate.totalRounds * 0.6)

		ShowConditionalGateEvent:FireClient(player, {
			type = "result",
			passed = passed,
			correctCount = gate.correctCount,
			totalRounds = gate.totalRounds,
			lastCorrect = isCorrect,
			lastExplanation = ch.explanation,
		})

		if gate.onComplete then
			gate.onComplete(passed)
		end

		activeGates[player.UserId] = nil
	else
		-- Siguiente ronda
		local nextCh = gate.challenges[gate.currentIndex]
		ShowConditionalGateEvent:FireClient(player, {
			type = "next",
			round = gate.currentIndex,
			totalRounds = gate.totalRounds,
			lastCorrect = isCorrect,
			lastExplanation = ch.explanation,
			correctCount = gate.correctCount,
			code = nextCh.code,
			variables = nextCh.variables,
			options = nextCh.options,
		})
	end
end)

function ConditionalGateServer.CancelForPlayer(player: Player)
	local gate = activeGates[player.UserId]
	if gate then
		gate.active = false
		activeGates[player.UserId] = nil
	end
end

game:GetService("Players").PlayerRemoving:Connect(function(player)
	ConditionalGateServer.CancelForPlayer(player)
end)

-- Función pública para pre-calentar el caché desde MainGame al arrancar
function ConditionalGateServer.PreheatCache(worldId)
	task.spawn(function()
		if cachedAIChallenges[worldId] then return end
		print("[ConditionalGate] Pre-calentando caché IA para mundo " .. worldId)
		local aiChallenges = generateAIChallenges(worldId)
		if aiChallenges then
			cachedAIChallenges[worldId] = aiChallenges
			print("[ConditionalGate] Caché IA lista para mundo " .. worldId
				.. " (" .. #aiChallenges .. " retos)")
		else
			warn("[ConditionalGate] No se pudo pre-calentar caché para mundo " .. worldId)
		end
	end)
end

return ConditionalGateServer
