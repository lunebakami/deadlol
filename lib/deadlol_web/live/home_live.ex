defmodule DeadlolWeb.HomeLive do
  @moduledoc "Landing page: asks for a Deadlock build ID (and optional hero ID)."
  use DeadlolWeb, :live_view

  import Ecto.Changeset

  @types %{build_id: :string, hero_id: :string}
  @example_build_id 1054

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(page_title: "Traduzir build", example_build_id: @example_build_id)
     |> assign_form(changeset(%{}))}
  end

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <section class="space-y-3">
        <h1 class="text-3xl font-bold tracking-tight">Traduza builds do Deadlock para o LoL</h1>
        <p class="text-base-content/80">
          Cole o ID de uma build do Deadlock e veja, item por item, o equivalente mais próximo
          em League of Legends — com tags, nível de confiança e o motivo da comparação.
        </p>
      </section>

      <div class="card border border-base-300 bg-base-200">
        <div class="card-body">
          <.form for={@form} id="build-form" phx-change="validate" phx-submit="submit">
            <.input
              field={@form[:build_id]}
              type="text"
              label="ID da build"
              inputmode="numeric"
              placeholder="ex.: 1054"
              autocomplete="off"
              required
            />
            <.input
              field={@form[:hero_id]}
              type="text"
              label="ID do herói (opcional)"
              inputmode="numeric"
              placeholder="ex.: 7"
              autocomplete="off"
            />
            <p class="mb-3 text-xs text-base-content/60">
              O ID do herói só é necessário se a build não for encontrada pela busca normal.
            </p>
            <.button variant="primary" phx-disable-with="Abrindo...">Ver tradução</.button>
          </.form>
        </div>
      </div>

      <p class="text-sm text-base-content/70">
        Não tem um ID em mãos? Veja um exemplo:
        <.link
          id="example-link"
          navigate={~p"/builds/#{@example_build_id}"}
          class="link link-primary"
        >
          build {@example_build_id}
        </.link>
      </p>
    </Layouts.app>
    """
  end

  @impl true
  def handle_event("validate", %{"build" => params}, socket) do
    changeset = params |> changeset() |> Map.put(:action, :validate)
    {:noreply, assign_form(socket, changeset)}
  end

  def handle_event("submit", %{"build" => params}, socket) do
    case params |> changeset() |> apply_action(:submit) do
      {:ok, %{build_id: build_id} = data} ->
        path =
          case data[:hero_id] do
            nil -> ~p"/builds/#{build_id}"
            hero_id -> ~p"/builds/#{build_id}?#{[hero_id: hero_id]}"
          end

        {:noreply, push_navigate(socket, to: path)}

      {:error, changeset} ->
        {:noreply, assign_form(socket, changeset)}
    end
  end

  defp assign_form(socket, changeset), do: assign(socket, form: to_form(changeset, as: :build))

  @doc false
  def changeset(params) do
    {%{}, @types}
    |> cast(params, Map.keys(@types))
    |> update_change(:build_id, &String.trim/1)
    |> update_change(:hero_id, &String.trim/1)
    |> validate_required([:build_id], message: "informe o ID da build")
    |> validate_positive_integer(:build_id)
    |> validate_positive_integer(:hero_id)
  end

  defp validate_positive_integer(changeset, field) do
    validate_change(changeset, field, fn ^field, value ->
      if value =~ ~r/^\d{1,18}$/ and String.to_integer(value) > 0,
        do: [],
        else: [{field, "deve ser um número inteiro positivo"}]
    end)
  end
end
