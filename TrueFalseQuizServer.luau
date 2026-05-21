--!strict
-- TrueFalseQuizServer.luau · ModuleScript · ServerStorage
-- Genera preguntas de verdadero/falso sobre condicionales usando IA
-- El jugador debe responder correctamente para reparar la terminal
-- ---------------------------------------------------------------------------

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HttpService       = game:GetService("HttpService")

local Config            = require(game.ServerStorage.Config)
local TrueFalseQuiz_W3  = require(game.ServerStorage.TrueFalseQuiz_W3)

local function evt(name: string): RemoteEvent
	local event = ReplicatedStorage:FindFirstChild(name)
	if not event then
		event = Instance.new("RemoteEvent")
		event.Name = name
		event.Parent = ReplicatedStorage
	end
	return event :: RemoteEvent
end

local ShowTrueFalseEvent    = evt("ShowTrueFalseQuiz")
local TrueFalseAnswerEvent  = evt("TrueFalseAnswer")

local QUESTIONS_PER_ROUND = 4
local REQUIRED_CORRECT    = 3

-- Banco de preguntas de fallback sobre condicionales
local FALLBACK_QUESTIONS = {
	{ statement = 'En Python, "if x = 5:" es la forma correcta de comparar x con 5.', answer = false, explanation = 'Se usa == para comparar, no = (que es asignación).' },
	{ statement = 'El bloque "else" se ejecuta cuando la condición del "if" es False.', answer = true, explanation = 'else es la rama alternativa que se ejecuta si el if es falso.' },
	{ statement = 'En Python, "elif" es una abreviatura de "else if".', answer = true, explanation = 'elif permite encadenar múltiples condiciones sin anidar.' },
	{ statement = 'Un "if" sin "else" genera un error de sintaxis en Python.', answer = false, explanation = 'El else es opcional. Puedes tener un if sin else.' },
	{ statement = 'En Python, la indentación determina qué código pertenece a cada bloque condicional.', answer = true, explanation = 'Python usa indentación en vez de llaves para delimitar bloques.' },
	{ statement = '"if True: print(1)" ejecutará el print.', answer = true, explanation = 'La condición True siempre se evalúa como verdadera.' },
	{ statement = '"if not False: print(1)" NO ejecutará el print.', answer = false, explanation = 'not False es True, así que sí se ejecuta el print.' },
	{ statement = 'Se pueden tener múltiples "elif" después de un "if".', answer = true, explanation = 'Puedes encadenar tantos elif como necesites.' },
	{ statement = 'En "if x > 5 and x < 10:", la condición es verdadera si x es 3.', answer = false, explanation = '3 no es mayor que 5, así que la condición es falsa.' },
	{ statement = '"if x == 5 or x == 10:" es verdadero si x vale 5.', answer = true, explanation = 'Con or, basta que una de las condiciones sea verdadera.' },
	{ statement = 'El operador != significa "igual a" en Python.', answer = false, explanation = '!= significa "distinto de". Igual es ==' },
	{ statement = 'En "if x:" con x = 0, el bloque if NO se ejecuta.', answer = true, explanation = '0 se evalúa como False en Python (falsy value).' },
}

type QuizQuestion = {
	statement: string,
	answer: boolean,
	explanation: string,
}

type WorldQuizConfig = {
	fallbackQuestions: {QuizQuestion},
	aiConcept: string,
}

local WORLD_CONFIGS: {[number]: WorldQuizConfig} = {
	[2] = {
		fallbackQuestions = FALLBACK_QUESTIONS,
		aiConcept = "condicionales (if, else, elif, operadores de comparación, operadores lógicos, truthy/falsy)",
	},
	[3] = {
		fallbackQuestions = TrueFalseQuiz_W3.FALLBACK_QUESTIONS,
		aiConcept = TrueFalseQuiz_W3.CONCEPT,
	},
}

local function getWorldConfig(worldId: number): WorldQuizConfig
	return WORLD_CONFIGS[worldId] or WORLD_CONFIGS[2]
end

local activeQuizzes: {[number]: {
	active: boolean,
	questions: {QuizQuestion},
	currentIndex: number,
	correctCount: number,
	onComplete: ((boolean) -> ())?,
}} = {}

-- Generar preguntas con IA
local function generateAIQuestions(worldId: number): {QuizQuestion}?
	local config = getWorldConfig(worldId)

	local body = {
		model    = "gpt-4o-mini",
		messages = {
			{
				role    = "system",
				content = "Eres un profesor de Python. Genera preguntas de verdadero o falso sobre "
					.. config.aiConcept .. "."
			},
			{
				role    = "user",
				content = string.format(
					'Devuelve SOLO un JSON array válido con %d objetos. '
					.. 'Cada objeto: {"statement":"<afirmación>","answer":<true/false>,"explanation":"<explicación>"}. '
					.. 'Mezcla preguntas verdaderas y falsas sobre %s. '
					.. 'No incluyas texto fuera del JSON.',
					QUESTIONS_PER_ROUND, config.aiConcept
				)
			},
		},
		max_tokens  = 300,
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
		warn("[TrueFalseQuiz] Error de conexión con OpenAI:", response)
		return nil
	end

	if not response.Success then
		warn("[TrueFalseQuiz] OpenAI respondió con HTTP", response.StatusCode, ":", response.Body)
		return nil
	end

	local data = HttpService:JSONDecode(response.Body)
	local content = ""

	if data.choices and data.choices[1] and data.choices[1].message then
			content = data.choices[1].message.content or ""
	end

	if content == "" then
		warn("[TrueFalseQuizServer] OpenAI devolvió respuesta vacía o inesperada:", response.Body)
		return nil
	end

	-- Parse the JSON array
	content = content:match("%[.-%]") or content:match("%[.*%]") or ""
	if content == "" then return nil end

	local ok, questions = pcall(function()
		return HttpService:JSONDecode(content)
	end)

	if not ok or type(questions) ~= "table" or #questions < 2 then
		warn("[TrueFalseQuiz] No se pudo parsear preguntas IA")
		return nil
	end

	-- Validate each question has required fields
	local valid: {QuizQuestion} = {}
	for _, q in ipairs(questions :: {any}) do
		if type(q.statement) == "string" and type(q.answer) == "boolean" and type(q.explanation) == "string" then
			table.insert(valid, {
				statement = q.statement,
				answer = q.answer,
				explanation = q.explanation,
			})
		end
	end

	return #valid >= 2 and valid or nil
end

-- Generar preguntas de fallback (shuffle del banco del mundo)
local function generateFallbackQuestions(worldId: number): {QuizQuestion}
	local config = getWorldConfig(worldId)
	local bank = config.fallbackQuestions
	local shuffled = {}
	for i, q in ipairs(bank) do
		shuffled[i] = {
			statement = q.statement,
			answer = q.answer,
			explanation = q.explanation,
		}
	end
	for i = #shuffled, 2, -1 do
		local j = math.random(i)
		shuffled[i], shuffled[j] = shuffled[j], shuffled[i]
	end
	local selected = {}
	for i = 1, math.min(QUESTIONS_PER_ROUND, #shuffled) do
		table.insert(selected, shuffled[i])
	end
	return selected
end

local cachedAIQuestions: {[number]: {QuizQuestion}} = {}

local TrueFalseQuizServer = {}

function TrueFalseQuizServer.StartForPlayer(player: Player, worldId: number, onComplete: (boolean) -> ())
	-- Usar cache IA si existe; si no, fallback inmediato + generar en fondo
	local questions = cachedAIQuestions[worldId] or generateFallbackQuestions(worldId)

	if cachedAIQuestions[worldId] then
		print("[TrueFalseQuiz] Usando preguntas IA para mundo " .. worldId)
	else
		print("[TrueFalseQuiz] Usando fallback para mundo " .. worldId)
		-- Generar IA en segundo plano para futuras partidas sin retrasar esta UI
		task.spawn(function()
			local aiQuestions = generateAIQuestions(worldId)
			if aiQuestions then
				cachedAIQuestions[worldId] = aiQuestions
				print("[TrueFalseQuiz] Preguntas IA cacheadas para mundo " .. worldId)
			end
		end)
	end

	activeQuizzes[player.UserId] = {
		active = true,
		questions = questions,
		currentIndex = 1,
		correctCount = 0,
		onComplete = onComplete,
	}

	-- Enviar primera pregunta al cliente YA
	local q = questions[1]
	ShowTrueFalseEvent:FireClient(player, {
		worldId = worldId,
		totalQuestions = #questions,
		requiredCorrect = REQUIRED_CORRECT,
		currentQuestion = 1,
		statement = q.statement,
	})

	print("[TrueFalseQuiz] Iniciado para " .. player.Name .. " con " .. #questions .. " preguntas")
end

-- Cliente envía respuesta (true o false)
TrueFalseAnswerEvent.OnServerEvent:Connect(function(player: Player, answer: boolean)
	local quiz = activeQuizzes[player.UserId]
	if not quiz or not quiz.active then return end

	local idx = quiz.currentIndex
	if idx > #quiz.questions then return end

	local question = quiz.questions[idx]
	local isCorrect = (answer == question.answer)

	if isCorrect then
		quiz.correctCount += 1
	end

	-- Avanzar a la siguiente pregunta o terminar
	quiz.currentIndex += 1
	local finished = quiz.currentIndex > #quiz.questions

	-- Si ya no puede alcanzar el mínimo, terminar
	local remaining = #quiz.questions - idx
	local canStillWin = (quiz.correctCount + remaining) >= REQUIRED_CORRECT

	if finished or not canStillWin then
		quiz.active = false
		local passed = quiz.correctCount >= REQUIRED_CORRECT

		-- Enviar resultado final
		ShowTrueFalseEvent:FireClient(player, {
			type = "result",
			passed = passed,
			correctCount = quiz.correctCount,
			totalQuestions = #quiz.questions,
			lastExplanation = question.explanation,
			lastCorrect = isCorrect,
			playerAnswer = answer,
			correctAnswer = question.answer,
		})

		if quiz.onComplete then
			quiz.onComplete(passed)
		end

		activeQuizzes[player.UserId] = nil
	else
			-- Enviar siguiente pregunta con feedback de la anterior
		local nextQ = quiz.questions[quiz.currentIndex]
		ShowTrueFalseEvent:FireClient(player, {
			type = "next",
			lastCorrect = isCorrect,
			lastExplanation = question.explanation,
			playerAnswer = answer,
			correctAnswer = question.answer,
			currentQuestion = quiz.currentIndex,
			totalQuestions = #quiz.questions,
			correctCount = quiz.correctCount,
			requiredCorrect = REQUIRED_CORRECT,
			statement = nextQ.statement,
		})
	end
end)

function TrueFalseQuizServer.CancelForPlayer(player: Player)
	local quiz = activeQuizzes[player.UserId]
	if quiz then
		quiz.active = false
		activeQuizzes[player.UserId] = nil
	end
end

game:GetService("Players").PlayerRemoving:Connect(function(player)
	TrueFalseQuizServer.CancelForPlayer(player)
end)

-- Función pública para pre-calentar el caché desde MainGame al arrancar
function TrueFalseQuizServer.PreheatCache(worldId)
	task.spawn(function()
		if cachedAIQuestions[worldId] then return end
		print("[TrueFalseQuiz] Pre-calentando caché IA para mundo " .. worldId)
		local aiQuestions = generateAIQuestions(worldId)
		if aiQuestions then
			cachedAIQuestions[worldId] = aiQuestions
			print("[TrueFalseQuiz] Caché IA lista para mundo " .. worldId
				.. " (" .. #aiQuestions .. " preguntas)")
		else
			warn("[TrueFalseQuiz] No se pudo pre-calentar caché para mundo " .. worldId)
		end
	end)
end

return TrueFalseQuizServer
