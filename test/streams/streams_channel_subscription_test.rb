require "test_helper"
require "action_cable"

class Turbo::StreamsChannelSubscriptionTest < ActionCable::Channel::TestCase
  tests Turbo::StreamsChannel

  teardown { Turbo.streams_channel_authorizer = nil }

  test "subscribes to a verified stream name" do
    subscribe signed_stream_name: signed_stream_name("stream")

    assert subscription.confirmed?
    assert_has_stream "stream"
  end

  test "rejects a stream name that cannot be verified" do
    subscribe signed_stream_name: "stream"

    assert subscription.rejected?
    assert_no_streams
  end

  test "has no authorizer by default" do
    assert_nil Turbo.streams_channel_authorizer
  end

  test "subscribes when the authorizer allows the subscription" do
    Turbo.streams_channel_authorizer = ->(channel, stream_name) { channel.current_user == "allowed" && stream_name == "stream" }
    stub_connection current_user: "allowed"

    subscribe signed_stream_name: signed_stream_name("stream")

    assert subscription.confirmed?
    assert_has_stream "stream"
  end

  test "rejects when the authorizer denies the subscription" do
    Turbo.streams_channel_authorizer = ->(channel, stream_name) { channel.current_user == "allowed" }
    stub_connection current_user: "revoked"

    subscribe signed_stream_name: signed_stream_name("stream")

    assert subscription.rejected?
    assert_no_streams
  end

  test "rejects when the authorizer returns nil" do
    Turbo.streams_channel_authorizer = ->(channel, stream_name) { nil }

    subscribe signed_stream_name: signed_stream_name("stream")

    assert subscription.rejected?
    assert_no_streams
  end

  test "does not call the authorizer when the stream name cannot be verified" do
    calls = 0
    Turbo.streams_channel_authorizer = ->(channel, stream_name) { calls += 1 }

    subscribe signed_stream_name: "stream"

    assert subscription.rejected?
    assert_equal 0, calls
  end

  test "rejects and reports the error when the authorizer raises" do
    Turbo.streams_channel_authorizer = ->(channel, stream_name) { raise ArgumentError, "lookup failed" }

    assert_error_reported(ArgumentError) do
      subscribe signed_stream_name: signed_stream_name("stream")
    end

    assert subscription.rejected?
    assert_no_streams
  end

  test "authorizes a signed stream name that was rendered for a custom channel" do
    Turbo.streams_channel_authorizer = ->(channel, stream_name) { false }
    signed_stream_name = SectionChannel.signed_stream_name("messages")

    subscribe signed_stream_name: signed_stream_name

    assert subscription.rejected?
    assert_no_streams
  end

  test "authorizer can locate the record a stream name starts with" do
    message = Message.create!(content: "hello!")
    located = nil
    Turbo.streams_channel_authorizer = ->(channel, stream_name) do
      located = GlobalID::Locator.locate(stream_name.split(":").first)
      located.present?
    end

    subscribe signed_stream_name: signed_stream_name([ message, :comments ])

    assert_equal message, located
    assert subscription.confirmed?
    assert_has_stream "#{message.to_gid_param}:comments"
  end

  test "documented authorizer rejects a deleted record and a plain string stream" do
    Turbo.streams_channel_authorizer = ->(channel, stream_name) do
      record = GlobalID::Locator.locate(stream_name.split(":").first)
      record.present?
    rescue ActiveRecord::RecordNotFound
      false
    end
    message = Message.create!(content: "hello!")
    signed_stream_name = signed_stream_name([ message, :comments ])
    message.destroy!

    assert_no_error_reported { subscribe signed_stream_name: signed_stream_name }
    assert subscription.rejected?

    subscribe signed_stream_name: signed_stream_name("stream")
    assert subscription.rejected?
    assert_no_streams
  end

  test "authorizer is not exposed as a channel action" do
    assert_empty Turbo::StreamsChannel.action_methods.grep(/allowed|authoriz/)
  end

  private
    def signed_stream_name(streamables)
      Turbo::StreamsChannel.signed_stream_name(streamables)
    end
end
