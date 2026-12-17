defmodule Blank.Pages.UsersLive do
  @moduledoc false
  alias Blank.Accounts.User
  alias Blank.Scope
  alias Blank.Types.UserStatus

  use Blank.AdminPage,
    schema: User,
    icon: "hero-user",
    index_fields: [:id, :email, :status],
    name: "user",
    plural_name: "users"

  defoverridable mount: 3, render: 1, handle_event: 3

  @impl true
  def mount(params, session, socket) do
    {:ok, socket} = super(params, session, socket)
    socket = assign(socket, deactivating_user: nil, rejecting_user: nil)

    if can_edit_users?(socket) do
      {:ok, socket}
    else
      prefix = socket.router.__blank_prefix__()

      socket =
        socket
        |> put_flash(:error, "You are not authorized to edit users.")
        |> redirect(to: prefix)

      {:ok, socket}
    end
  end

  @impl true
  def render(%{live_action: action} = assigns) when action in [:index, :import, :export] do
    ~H"""
    <AdminPage.admin_index {assigns}>
      <:dialogs>
        <.modal
          :if={@deactivating_user}
          id="deactivate-modal"
          show
          on_cancel={JS.push("close-deactivate")}
        >
          <h2>Deactivate {@deactivating_user.email}</h2>
          <p>
            Open sessions end now, and this user cannot sign in again until an admin reactivates them.
          </p>
          <.simple_form for={%{}} phx-submit="deactivate">
            <.input type="textarea" name="reason" value="" label="Reason" required />
            <:actions>
              <.button type="submit">Deactivate</.button>
            </:actions>
          </.simple_form>
        </.modal>
        <.modal
          :if={@rejecting_user}
          id="reject-modal"
          show
          on_cancel={JS.push("close-reject")}
        >
          <h2>Reject {@rejecting_user.email}</h2>
          <p>
            This user cannot sign in until an admin reactivates them.
          </p>
          <.simple_form for={%{}} phx-submit="reject">
            <.input type="textarea" name="reason" value="" label="Reason" required />
            <:actions>
              <.button type="submit">Reject</.button>
            </:actions>
          </.simple_form>
        </.modal>
      </:dialogs>
      <:row_actions :let={{_id, item}}>
        <button
          :if={item.status == :pending}
          type="button"
          id={"approve-user-#{item.id}"}
          phx-click="approve"
          phx-value-id={item.id}
          class="text-primary/80 hover:text-primary"
        >
          Approve
        </button>
        <button
          :if={item.status == :pending}
          type="button"
          id={"reject-user-#{item.id}"}
          phx-click="open-reject"
          phx-value-id={item.id}
          class="text-error hover:text-error/70"
        >
          Reject
        </button>
        <button
          :if={item.status == :active}
          type="button"
          id={"deactivate-user-#{item.id}"}
          phx-click="open-deactivate"
          phx-value-id={item.id}
          class="text-error hover:text-error/70"
        >
          Deactivate
        </button>
        <button
          :if={UserStatus.refused?(item.status)}
          type="button"
          id={"reactivate-user-#{item.id}"}
          phx-click="reactivate"
          phx-value-id={item.id}
          class="text-primary/80 hover:text-primary"
        >
          Reactivate
        </button>
      </:row_actions>
    </AdminPage.admin_index>
    """
  end

  def render(%{live_action: :edit} = assigns) do
    ~H"""
    <h2>Edit roles for {@item.email}</h2>
    <.simple_form for={%{}} phx-submit="save-roles">
      <%= for role <- allowed_roles() do %>
        <label>
          <input
            type="checkbox"
            name="roles[]"
            value={role}
            checked={role in @item.roles}
          />
          {role}
        </label>
      <% end %>
      <:actions>
        <.button type="submit">Update roles</.button>
      </:actions>
    </.simple_form>
    <h3>External ID</h3>
    <.simple_form for={%{}} phx-submit="save-external-id">
      <label>
        External ID
        <input
          type="text"
          name="external_id"
          value={@item.external_id || ""}
        />
      </label>
      <:actions>
        <.button type="submit">Update external ID</.button>
      </:actions>
    </.simple_form>
    """
  end

  def render(assigns), do: super(assigns)

  @impl true
  def handle_event("save-roles", params, socket) do
    if can_edit_users?(socket) do
      roles =
        Map.get(params, "roles", [])
        |> Enum.map(&String.to_existing_atom/1)

      update_user_roles(socket, roles)
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event("open-deactivate", %{"id" => id}, socket) do
    if can_edit_users?(socket) do
      case Blank.Accounts.get_user(id) do
        nil -> {:noreply, socket}
        user -> {:noreply, assign(socket, :deactivating_user, user)}
      end
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event("close-deactivate", _params, socket) do
    if can_edit_users?(socket) do
      {:noreply, assign(socket, :deactivating_user, nil)}
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event("deactivate", %{"reason" => reason}, socket) do
    if can_edit_users?(socket) do
      reason = String.trim(reason || "")

      if reason == "" do
        {:noreply, put_flash(socket, :error, "A reason is required to deactivate a user.")}
      else
        deactivate_user(socket, reason)
      end
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event("reactivate", %{"id" => id}, socket) do
    if can_edit_users?(socket) do
      case Blank.Accounts.get_user(id) do
        nil -> {:noreply, socket}
        user -> reactivate_user(socket, user)
      end
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  @impl true
  def handle_event("save-external-id", params, socket) do
    if can?(socket.assigns.current_user, :update, %Scope{resource_type: :user}) do
      update_external_id(socket, Map.get(params, "external_id"))
    else
      {:noreply,
       socket
       |> put_flash(:error, "You are not authorized to edit users.")
       |> push_patch(to: socket.assigns.active_link.url)}
    end
  end

  def handle_event("open-reject", %{"id" => id}, socket) do
    if can_edit_users?(socket) do
      case Blank.Accounts.get_user(id) do
        nil -> {:noreply, socket}
        user -> {:noreply, assign(socket, :rejecting_user, user)}
      end
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event("close-reject", _params, socket) do
    if can_edit_users?(socket) do
      {:noreply, assign(socket, :rejecting_user, nil)}
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event("reject", %{"reason" => reason}, socket) do
    if can_edit_users?(socket) do
      reason = String.trim(reason || "")

      if reason == "" do
        {:noreply, put_flash(socket, :error, "A reason is required to reject a user.")}
      else
        reject_user(socket, reason)
      end
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event("approve", %{"id" => id}, socket) do
    if can_edit_users?(socket) do
      case Blank.Accounts.get_user(id) do
        nil -> {:noreply, socket}
        user -> approve_user(socket, user)
      end
    else
      {:noreply, deny_user_edit(socket)}
    end
  end

  def handle_event(event, params, socket), do: super(event, params, socket)

  defp update_user_roles(socket, roles) do
    case Blank.Accounts.update_roles(socket.assigns.item, roles,
           source: "admin_ui",
           audit_context: socket.assigns.audit_context
         ) do
      {:ok, _user} ->
        socket
        |> put_flash(:info, "Roles updated successfully")
        |> push_patch(to: socket.assigns.active_link.url)
        |> then(&{:noreply, &1})

      {:error, %Ecto.Changeset{} = changeset} ->
        errors =
          changeset
          |> Ecto.Changeset.traverse_errors(fn {msg, _opts} -> msg end)
          |> Enum.map_join("; ", fn {field, msgs} -> "#{field}: #{Enum.join(msgs, ", ")}" end)

        socket
        |> put_flash(:error, "Failed to update roles: #{errors}")
        |> push_patch(to: socket.assigns.active_link.url)
        |> then(&{:noreply, &1})
    end
  end

  defp deactivate_user(%{assigns: %{deactivating_user: nil}} = socket, _reason) do
    {:noreply, put_flash(socket, :error, "Open a user before deactivating.")}
  end

  defp deactivate_user(socket, reason) do
    case Blank.Accounts.change_status(
           socket.assigns.deactivating_user,
           :deactivated,
           socket.assigns.audit_context,
           reason
         ) do
      {:ok, updated_user} ->
        socket
        |> assign(:deactivating_user, nil)
        |> stream_insert(:items, updated_user)
        |> put_flash(:info, "User deactivated successfully")
        |> then(&{:noreply, &1})

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Failed to deactivate the user.")}
    end
  end

  defp reactivate_user(socket, user) do
    case Blank.Accounts.change_status(
           user,
           :active,
           socket.assigns.audit_context,
           nil
         ) do
      {:ok, updated_user} ->
        socket
        |> stream_insert(:items, updated_user)
        |> put_flash(:info, "User reactivated successfully")
        |> then(&{:noreply, &1})

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Failed to reactivate the user.")}
    end
  end

  defp reject_user(%{assigns: %{rejecting_user: nil}} = socket, _reason) do
    {:noreply, put_flash(socket, :error, "Open a user before rejecting.")}
  end

  defp reject_user(socket, reason) do
    case Blank.Accounts.change_status(
           socket.assigns.rejecting_user,
           :rejected,
           socket.assigns.audit_context,
           reason
         ) do
      {:ok, updated_user} ->
        socket
        |> assign(:rejecting_user, nil)
        |> stream_insert(:items, updated_user)
        |> put_flash(:info, "User rejected successfully")
        |> then(&{:noreply, &1})

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Failed to reject the user.")}
    end
  end

  defp approve_user(socket, user) do
    case Blank.Accounts.change_status(
           user,
           :active,
           socket.assigns.audit_context,
           nil
         ) do
      {:ok, updated_user} ->
        socket
        |> stream_insert(:items, updated_user)
        |> put_flash(:info, "User approved successfully")
        |> then(&{:noreply, &1})

      {:error, _reason} ->
        {:noreply, put_flash(socket, :error, "Failed to approve the user.")}
    end
  end

  defp can_edit_users?(socket) do
    can?(socket.assigns.current_user, :update, %Scope{resource_type: :user})
  end

  defp deny_user_edit(socket) do
    socket
    |> put_flash(:error, "You are not authorized to edit users.")
    |> push_patch(to: socket.assigns.active_link.url)
  end

  defp update_external_id(socket, external_id) do
    case Blank.Accounts.update_external_id(
           socket.assigns.item,
           external_id,
           socket.assigns.audit_context
         ) do
      {:ok, _user} ->
        socket
        |> put_flash(:info, "External ID updated successfully")
        |> push_patch(to: socket.assigns.active_link.url)
        |> then(&{:noreply, &1})

      {:error, %Ecto.Changeset{} = changeset} ->
        errors =
          changeset
          |> Ecto.Changeset.traverse_errors(fn {msg, _opts} -> msg end)
          |> Enum.map_join("; ", fn {field, msgs} -> "#{field}: #{Enum.join(msgs, ", ")}" end)

        socket
        |> put_flash(:error, "Failed to update external ID: " <> errors)
        |> push_patch(to: socket.assigns.active_link.url)
        |> then(&{:noreply, &1})
    end
  end

  defp allowed_roles do
    Blank.Config.allowed_roles()
    |> Enum.sort()
  end
end
