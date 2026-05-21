-- AIScriptGenerator.luau
-- ModuleScript · ServerStorage
--
-- Genera retos de debugging en Python usando OpenAI gpt-4o-mini.
-- Incluye reintentos automáticos y extractor de JSON robusto.
-- ---------------------------------------------------------------------------

local HttpService = game:GetService("HttpService")
local Config      = require(game.ServerStorage.Config)

local API_KEY = Config.OPENAI_KEY
--local API_URL = "https://gateway.ai.cloudflare.com/v1/e99f623fe1a61cb150ad387bef325afd/thedebugzone/compat/chat/completions"
local API_URL = "https://api.openai.com/v1/chat/completions"
local MODEL   = "gpt-4o-mini" 

local MAX_RETRIES = 3
local RETRY_DELAY = 2.5

local AIScriptGenerator = {}

-- Extrae el primer objeto JSON completo rastreando profundidad de llaves.
-- Tolera saltos de línea, texto antes/después y bloques markdown.
local function extractJSON(text: string)
	local startPos = text:find("{")
	if not startPos then return nil end

	local depth  = 0
	local inStr  = false
	local escape = false

	for i = startPos, #text do
		local ch = text:sub(i, i)
		if escape then
			escape = false
		elseif ch == "\\" and inStr then
			escape = true
		elseif ch == '"' then
			inStr = not inStr
		elseif not inStr then
			if ch == "{" then
				depth = depth + 1
			elseif ch == "}" then
				depth = depth - 1
				if depth == 0 then
					return text:sub(startPos, i)
				end
			end
		end
	end
	return nil
end

function AIScriptGenerator.GenerateScript(concept)

	local systemPrompt = "Actúa como profesor experto en Python."

	local userPrompt =
		"Devuelve SOLO UN ÚNICO OBJETO JSON VÁLIDO en una sola línea, " ..
		"sin bloques de código, sin markdown, sin texto antes ni después. " ..
		"Formato exacto: " ..
		'{"code":"<codigo con error>","expected":"<codigo corregido>","isCorrect":false} ' ..
		"Escapa los saltos de línea dentro de los strings como \\n. " ..
		"Escapa las comillas internas como \\\". " ..
		string.format(
			'Genera un ejemplo de código Python con un error intencional sobre "%s".',
			concept
		)

	local body = {
		model      = "gpt-4o-mini",
		messages   = {
			{ role = "system", content = systemPrompt },
			{ role = "user",   content = userPrompt   },
		},
		max_tokens  = 300,
		temperature = 0.3,
	}

	local headers = {
		["Content-Type"]  = "application/json",
		["Authorization"] = "Bearer " .. API_KEY,
	}

	local encodedBody = HttpService:JSONEncode(body)

	for attempt = 1, MAX_RETRIES do

		local success, response = pcall(function()
			return HttpService:RequestAsync({
				Url     = API_URL,
				Method  = "POST",
				Headers = headers,
				Body    = encodedBody,
			})
		end)

		if not success then
			warn(string.format("[AIScriptGenerator] Intento %d — error de red: %s",
				attempt, tostring(response)))
			if attempt < MAX_RETRIES then task.wait(RETRY_DELAY) end

		elseif not response.Success then
			local status = response.StatusCode
			if (status == 429 or status == 503) and attempt < MAX_RETRIES then
				warn(string.format(
					"[AIScriptGenerator] Intento %d — HTTP %d. Reintentando en %.1fs...",
					attempt, status, RETRY_DELAY))
				task.wait(RETRY_DELAY)
			else
				warn(string.format("[AIScriptGenerator] Error HTTP %d: %s",
					status, response.StatusMessage))
				return nil
			end

		else
			-- Parsear respuesta de OpenAI chat/completions
			local ok, data = pcall(function()
				return HttpService:JSONDecode(response.Body)
			end)

			if not ok then
				warn("[AIScriptGenerator] No se pudo decodificar la respuesta")
				return nil
			end

			local content = ""
			if data.choices and data.choices[1] and data.choices[1].message then
				content = data.choices[1].message.content or ""
			end

			if content == "" then
				warn("[AIScriptGenerator] OpenAI devolvió texto vacío (intento " .. attempt .. ")")
				if attempt < MAX_RETRIES then task.wait(RETRY_DELAY) end

			else
				-- Limpiar markdown si viene
				content = content:gsub("```json", ""):gsub("```", "")
				content = content:match("^%s*(.-)%s*$") or content

				local jsonStr = extractJSON(content)

				if not jsonStr then
					warn("[AIScriptGenerator] No se encontró JSON válido en la respuesta:")
					print(content)
					if attempt < MAX_RETRIES then task.wait(RETRY_DELAY) end

				else
					local parsed, challenge = pcall(function()
						return HttpService:JSONDecode(jsonStr)
					end)

					if parsed and typeof(challenge) == "table" and challenge.code then
						challenge.code     = challenge.code:gsub("\\n", "\n")
						challenge.expected = (challenge.expected or ""):gsub("\\n", "\n")
						print(string.format(
							"[AIScriptGenerator] Reto generado (intento %d) — concepto: %s",
							attempt, concept))
						return challenge
					else
						warn("[AIScriptGenerator] JSON inválido (intento " .. attempt .. "):")
						print(jsonStr)
						if attempt < MAX_RETRIES then task.wait(RETRY_DELAY) end
					end
				end
			end
		end
	end

	warn("[AIScriptGenerator] Todos los intentos fallaron para: " .. concept)
	return nil
end

return AIScriptGenerator
