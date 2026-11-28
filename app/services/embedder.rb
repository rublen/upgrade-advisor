class Embedder
  NO_PREFIXES = { query: "", document: "" }.freeze
  PREFIXES = {
    "nomic-embed-text" => { query: "search_query: ", document: "search_document: " }
    # "bge-m3" => NO_PREFIXES,
  }.freeze

  # Nomic Atlas adds the task prefix itself from task_type, so texts are sent without PREFIXES.
  # Its vectors match Ollama's nomic-embed-text:v1.5 with prefixes (cosine ~0.99997).
  ATLAS_TASK_TYPES = { query: "search_query", document: "search_document" }.freeze
  ATLAS_DIMENSIONS = 768 # matches to ollama nomic-embed-text dimension

  # @param texts [String, Array<String>] [ "text1", "text2", ... ]
  # @param role [Symbol] :query or :document
  # @return [Array<Array<Float>>] [ [vector1],  [vector2], ... ]
  def self.call(texts, role:)
    self.new(texts, role).embed
  end

  def embed
    response = connection.post(request_path) do |req|
      req.body = request_body.to_json
    end

    JSON.parse(response.body).fetch("embeddings")
  end

  private

  def initialize(texts, role)
    @texts = texts
    @role = role
  end

  def connection
    Faraday.new(base_url, request: { open_timeout: 5, timeout: 60 }) do |builder|
      builder.request :authorization, "Bearer", api_key if provider == "nomic_atlas"
      builder.request :json # Sets the Content-Type header to application/json on each request
      builder.response :raise_error # raise Faraday::Error on status code 4xx or 5xx
    end
  end

  def request_path
    { "ollama" => "embed", "nomic_atlas" => "embedding/text" }.fetch(provider)
  end

  def request_body
    case provider
    when "ollama"
      { model: model, input: prepared_texts, truncate: false }
    when "nomic_atlas"
      # Atlas never rejects long texts; "truncate" keeps the model's own limit (~2048 tokens), like Ollama's context
      { model: model, texts: Array(@texts), task_type: ATLAS_TASK_TYPES.fetch(@role),
        dimensionality: ATLAS_DIMENSIONS, long_text_mode: "truncate" }
    end
  end

  def provider
    name = config[:provider].presence || "ollama"
    name.presence_in(%w[ollama nomic_atlas]) || raise("EMBEDDING_PROVIDER must be ollama or nomic_atlas, got #{name.inspect}")
  end

  def base_url
    config[:base_url].presence || raise("EMBEDDING_BASE_URL is not set")
  end

  def model
    config[:model].presence || raise("EMBEDDING_MODEL is not set")
  end

  def api_key
    config[:api_key].presence || raise("EMBEDDING_MODEL_API_KEY is not set")
  end

  def config
    Rails.application.config.x.models.embedding
  end

  def prepared_texts
    return "#{task_instruction_prefix}#{@texts}" if @texts.is_a? String

    @texts.map { |text| "#{task_instruction_prefix}#{text}" }
  end

  def task_instruction_prefix
    prefixes = PREFIXES.fetch(model.split(":").first) { raise "No prefixes defined for embedding model #{model}" }
    prefixes.fetch(@role) # KeyError for an unknown role
  end
end
