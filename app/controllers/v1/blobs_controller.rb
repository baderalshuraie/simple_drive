require "base64"

module V1
  # The HTTP interface. It speaks JSON and Base64, and knows nothing about
  # which storage backend is in use: that is BlobService's and Storage's job.
  class BlobsController < ApplicationController
    class InvalidRequest < StandardError; end

    # rescue_from: later declarations take precedence over earlier ones.
    rescue_from Storage::Error, with: :storage_failed
    rescue_from Storage::ConfigurationError, with: :misconfigured
    rescue_from ActiveRecord::RecordNotFound, with: :not_found
    rescue_from ActiveRecord::RecordNotUnique, with: :duplicate
    rescue_from ActiveRecord::RecordInvalid, with: :invalid_record
    rescue_from InvalidRequest, with: :invalid_request

    # POST /v1/blobs  {"id": "...", "data": "<base64>"}
    def create
      blob = BlobService.new.create(id: blob_id_param, data: decoded_data)
      render json: { id: blob.id, size: blob.size.to_s, created_at: format_time(blob.created_at) },
             status: :created
    end

    # GET /v1/blobs/:id
    def show
      blob, data = BlobService.new.find(params[:id])
      render json: {
        id: blob.id,
        data: Base64.strict_encode64(data),
        size: blob.size.to_s, # a string, as in the brief's example ("27")
        created_at: format_time(blob.created_at)
      }
    end

    private

    def blob_id_param
      id = params[:id]
      raise InvalidRequest, "id must be a non-empty string" unless id.is_a?(String) && !id.empty?

      id
    end

    # Strict decoding rejects anything that is not canonical Base64: invalid
    # characters, missing padding, embedded newlines or whitespace.
    def decoded_data
      encoded = params[:data]
      raise InvalidRequest, "data must be a Base64-encoded string" unless encoded.is_a?(String)

      Base64.strict_decode64(encoded)
    rescue ArgumentError
      raise InvalidRequest, "data is not valid Base64"
    end

    # UTC, ISO 8601, second precision: "2023-01-22T21:37:55Z".
    def format_time(time)
      time.utc.iso8601
    end

    def invalid_request(error)
      render json: { error: error.message }, status: :unprocessable_content
    end

    def invalid_record(error)
      render json: { error: error.record.errors.full_messages.to_sentence }, status: :unprocessable_content
    end

    def duplicate
      render json: { error: "A blob with this id already exists" }, status: :conflict
    end

    def not_found
      render json: { error: "Blob not found" }, status: :not_found
    end

    # The backend failed (network down, disk full, data missing...). Details go
    # to the log, not to the client.
    def storage_failed(error)
      Rails.logger.error("[storage] #{error.class}: #{error.message}")
      render json: { error: "Storage backend error" }, status: :bad_gateway
    end

    def misconfigured(error)
      Rails.logger.error("[storage] #{error.message}")
      render json: { error: "Storage is not configured correctly" }, status: :internal_server_error
    end
  end
end
