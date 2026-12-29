local function greet(name, greeting, punctuation)
    print(string.format('%s, %s%s', greeting, name, punctuation))
end

greet('Hello', 'world', '!')

local window = { width = 80, height = 24, title = 'Argonaut, the argument wrangler', border = 'rounded' }
