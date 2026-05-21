-- AITutor.luau · ModuleScript · ServerStorage
-- Analiza el código del estudiante cuando falla y genera feedback del Ing. Vector Hertz Volt

local HttpService = game:GetService("HttpService")
local Config = require(game.ServerStorage.Config)

local API_URL = "https://api.openai.com/v1/chat/completions"

local AITutor = {}

-- Caché local para evitar llamadas repetidas con el mismo código
local feedbackCache = {}

-- Construye un hash simple del input para cachear
local function hashKey(studentCode, expectedCode)
	return HttpService:JSONEncode({
		s = studentCode:sub(1, 200),
		e = expectedCode:sub(1, 200)
	})
end

-- Función principal: analiza el intento del estudiante
-- @param challenge: tabla con .code (buggy), .expected (solución), .concept
-- @param studentCode: lo que el jugador escribió
-- @return string con feedback pedagógico en español
function AITutor.AnalyzeAttempt(challenge, studentCode, worldConcept)
	local key = hashKey(studentCode or "", challenge.expected or "")
	if feedbackCache[key] then
		return feedbackCache[key]
	end

	local systemPrompt =
		"Eres el Ing. Vector Hertz Volt, el Ingeniero Jefe de Sistemas de NEXUS. " ..
		"Un Guardian (jugador) intenta corregir codigo Python con bugs en 'The Debug Zone: Quarantine Guard'. " ..
		"Tu trabajo es analizar si entendio el concepto y dar feedback pedagogico. " ..
		"Responde SIEMPRE en espanol, maximo 4 oraciones cortas. " ..
		"Tono: directo, tecnico, como un ingeniero de sistemas hablando por terminal. Llama al jugador 'Guardian'. Firma como '— Ing. V.H. Volt'. " ..
		"NO repitas el codigo completo. " ..
		"REGLAS: 1) Analiza si el codigo del estudiante refleja comprension del concepto. " ..
		"2) Si hay errores, explica el CONCEPTO que no aplico correctamente (ej: 'el operador == compara, = asigna', 'yield crea generadores, return no'). " ..
		"3) Señala el error exacto del jugador sin decir directamente la solucion. Explica el principio general. " ..
		"4) Si el estudiante esta cerca pero fallo en un detalle, reconoce su avance y senala el detalle. " ..
		"5) Si no cambio nada, explica brevemente el concepto que debia aplicar."

	local userPrompt = string.format(
		"Concepto del mundo: %s\n\n" ..
			"Código con bug original:\n%s\n\n" ..
			"Intento del estudiante:\n%s\n\n" ..
			"Solución correcta:\n%s\n\n" ..
			"Analiza si el estudiante entendio o no el concepto involucrado. " ..
			"Si su codigo tiene errores, explica el concepto que no aplico bien, no los detalles de linea. " ..
			"Si esta cerca o hizo un cambio parcial, reconocelo y guialo. " ..
			"Maximo 3 oraciones, enfocate en el concepto no en la linea exacta.",
		worldConcept or "Python básico",
		challenge.code or "",
		studentCode or "",
		challenge.expected or ""
	)

	local body = {
		model       = "gpt-4o-mini",
		messages    = {
			{ role = "system", content = systemPrompt },
			{ role = "user",   content = userPrompt   },
		},
		max_tokens  = 200,
		temperature = 0.5,
	}

	local headers = {
		["Content-Type"]  = "application/json",
		["Authorization"] = "Bearer " .. Config.OPENAI_KEY,
	}

	local success, response = pcall(function()
		return HttpService:RequestAsync({
			Url = API_URL,
			Method = "POST",
			Headers = headers,
			Body = HttpService:JSONEncode(body)
		})
	end)

	if not success then
		warn("[Ing.Volt] Error de conexion:", response)
		return "Guardian, revisa linea por linea: hay un error de sintaxis o logica. Compara cada palabra clave y operador con lo que Python requiere. — Ing. V.H. Volt"
	end

	if not response.Success then
		warn("[Ing.Volt] API fallo:", response.StatusCode, response.Body)
		return "El Ing. Vector Hertz Volt esta temporalmente offline. Revisa tu codigo linea por linea, Guardian. Fijate en dos puntos, indentacion y operadores. — Ing. V.H. Volt"
	end

	local data = HttpService:JSONDecode(response.Body)
	local feedback = ""

	if data.choices and data.choices[1] and data.choices[1].message then
			feedback = data.choices[1].message.content or ""
	end

	feedback = feedback:gsub("^%s+", ""):gsub("%s+$", "")

	if feedback == "" then
		feedback = "Guardian, el bug esta en una linea especifica. Compara tu intento con la solucion: falta algo o hay algo de mas? — Ing. V.H. Volt"
	end

	-- Guarda en caché
	feedbackCache[key] = feedback
	return feedback
end

-- Limpia caché cada cierto tiempo para no consumir memoria
task.spawn(function()
	while true do
		task.wait(600) -- 10 minutos
		local count = 0
		for _ in pairs(feedbackCache) do count = count + 1 end
		if count > 100 then
			feedbackCache = {}
			print("[Ing.Volt] Cache limpiado")
		end
	end
end)

return AITutor