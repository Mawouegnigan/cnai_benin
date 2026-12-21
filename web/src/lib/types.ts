
export type Json = string | number | boolean | null | { [key: string]: Json | undefined } | Json[]

export type Database = {
  
  "graphql_public": {
          Tables: {
            [_ in never]: never
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "graphql":
{ Args: { "extensions"?: Json,"operationName"?: string,"query"?: string,"variables"?: Json }; Returns: Json
                           }
          }
          Enums: {
            [_ in never]: never
          }
          CompositeTypes: {
            [_ in never]: never
          }
        },"public": {
          Tables: {
            "acceptations_documents": {
                  Row: {
                    "accepte_le": string,"document": string,"id": string,"profil_id": string,"version": string
                  }
                  ComputedFields: never
                  Insert: {
                    "accepte_le"?: string,"document": string,"id"?: string,"profil_id": string,"version": string
                  }
                  Update: {
                    "accepte_le"?: string,"document"?: string,"id"?: string,"profil_id"?: string,"version"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "acceptations_documents_profil_id_fkey"
      columns: ["profil_id"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "acceptations_documents_version_fk"
      columns: ["document","version"]
isOneToOne: false
      referencedRelation: "documents_versions"
      referencedColumns: ["document","version"]
    }
                  ]
                },"actualites": {
                  Row: {
                    "auteur_id": string | null,"contenu": string | null,"created_at": string,"fichier_path": string | null,"id": string,"publiee": boolean,"publiee_le": string | null,"rubrique": Database["public"]['Enums']["rubrique_contenu"],"titre": string,"type_media": Database["public"]['Enums']["type_media"],"updated_at": string,"video_url": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "auteur_id"?: string | null,"contenu"?: string | null,"created_at"?: string,"fichier_path"?: string | null,"id"?: string,"publiee"?: boolean,"publiee_le"?: string | null,"rubrique": Database["public"]['Enums']["rubrique_contenu"],"titre": string,"type_media": Database["public"]['Enums']["type_media"],"updated_at"?: string,"video_url"?: string | null
                  }
                  Update: {
                    "auteur_id"?: string | null,"contenu"?: string | null,"created_at"?: string,"fichier_path"?: string | null,"id"?: string,"publiee"?: boolean,"publiee_le"?: string | null,"rubrique"?: Database["public"]['Enums']["rubrique_contenu"],"titre"?: string,"type_media"?: Database["public"]['Enums']["type_media"],"updated_at"?: string,"video_url"?: string | null
                  }
                  Relationships: [
                    
                  ]
                },"adhesions": {
                  Row: {
                    "annee": number | null,"created_at": string,"date_debut": string,"date_fin": string,"id": string,"montant_fcfa": number,"paiement_id": string | null,"profil_id": string,"type": Database["public"]['Enums']["type_adhesion"],"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "annee"?: never,"created_at"?: string,"date_debut": string,"date_fin": string,"id"?: string,"montant_fcfa": number,"paiement_id"?: string | null,"profil_id": string,"type": Database["public"]['Enums']["type_adhesion"],"updated_at"?: string
                  }
                  Update: {
                    "annee"?: never,"created_at"?: string,"date_debut"?: string,"date_fin"?: string,"id"?: string,"montant_fcfa"?: number,"paiement_id"?: string | null,"profil_id"?: string,"type"?: Database["public"]['Enums']["type_adhesion"],"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "adhesions_paiement_id_fkey"
      columns: ["paiement_id"]
isOneToOne: true
      referencedRelation: "paiements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "adhesions_profil_id_fkey"
      columns: ["profil_id"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    }
                  ]
                },"annonces": {
                  Row: {
                    "active": boolean,"auteur_id": string | null,"created_at": string,"id": string,"lien": string | null,"ordre": number,"texte": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"auteur_id"?: string | null,"created_at"?: string,"id"?: string,"lien"?: string | null,"ordre"?: number,"texte": string,"updated_at"?: string
                  }
                  Update: {
                    "active"?: boolean,"auteur_id"?: string | null,"created_at"?: string,"id"?: string,"lien"?: string | null,"ordre"?: number,"texte"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"cartes_membre": {
                  Row: {
                    "code_verification": string,"emise_le": string,"id": string,"profil_id": string,"revoquee_le": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "code_verification": string,"emise_le"?: string,"id"?: string,"profil_id": string,"revoquee_le"?: string | null
                  }
                  Update: {
                    "code_verification"?: string,"emise_le"?: string,"id"?: string,"profil_id"?: string,"revoquee_le"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "cartes_membre_profil_id_fkey"
      columns: ["profil_id"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    }
                  ]
                },"communes": {
                  Row: {
                    "created_at": string,"departement_id": number,"id": number,"nom": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"departement_id": number,"id"?: never,"nom": string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"departement_id"?: number,"id"?: never,"nom"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "communes_departement_id_fkey"
      columns: ["departement_id"]
isOneToOne: false
      referencedRelation: "departements"
      referencedColumns: ["id"]
    }
                  ]
                },"compteurs_matricule": {
                  Row: {
                    "dernier_numero": number,"id": number
                  }
                  ComputedFields: never
                  Insert: {
                    "dernier_numero"?: number,"id"?: number
                  }
                  Update: {
                    "dernier_numero"?: number,"id"?: number
                  }
                  Relationships: [
                    
                  ]
                },"compteurs_quittance": {
                  Row: {
                    "annee": number,"dernier_numero": number
                  }
                  ComputedFields: never
                  Insert: {
                    "annee": number,"dernier_numero"?: number
                  }
                  Update: {
                    "annee"?: number,"dernier_numero"?: number
                  }
                  Relationships: [
                    
                  ]
                },"cotisations": {
                  Row: {
                    "created_at": string,"id": string,"mois": string,"paiement_id": string,"profil_id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"id"?: string,"mois": string,"paiement_id": string,"profil_id": string
                  }
                  Update: {
                    "created_at"?: string,"id"?: string,"mois"?: string,"paiement_id"?: string,"profil_id"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "cotisations_paiement_id_fkey"
      columns: ["paiement_id"]
isOneToOne: false
      referencedRelation: "paiements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "cotisations_profil_id_fkey"
      columns: ["profil_id"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    }
                  ]
                },"departements": {
                  Row: {
                    "code": string,"created_at": string,"id": number,"nom": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "code": string,"created_at"?: string,"id"?: never,"nom": string,"updated_at"?: string
                  }
                  Update: {
                    "code"?: string,"created_at"?: string,"id"?: never,"nom"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"documents_versions": {
                  Row: {
                    "courante": boolean,"cree_le": string,"document": string,"version": string
                  }
                  ComputedFields: never
                  Insert: {
                    "courante"?: boolean,"cree_le"?: string,"document": string,"version": string
                  }
                  Update: {
                    "courante"?: boolean,"cree_le"?: string,"document"?: string,"version"?: string
                  }
                  Relationships: [
                    
                  ]
                },"journal_admin": {
                  Row: {
                    "acteur_id": string | null,"action": Database["public"]['Enums']["action_admin"],"cible_profil_id": string | null,"created_at": string,"details": NonNullable<Json>,"id": string
                  }
                  ComputedFields: never
                  Insert: {
                    "acteur_id"?: string | null,"action": Database["public"]['Enums']["action_admin"],"cible_profil_id"?: string | null,"created_at"?: string,"details"?: NonNullable<Json>,"id"?: string
                  }
                  Update: {
                    "acteur_id"?: string | null,"action"?: Database["public"]['Enums']["action_admin"],"cible_profil_id"?: string | null,"created_at"?: string,"details"?: NonNullable<Json>,"id"?: string
                  }
                  Relationships: [
                    
                  ]
                },"mandats_bureau": {
                  Row: {
                    "created_at": string,"cree_par": string | null,"date_debut": string,"date_fin": string | null,"departement_id": number | null,"id": string,"niveau": Database["public"]['Enums']["niveau_bureau"],"poste_id": number,"profil_id": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"cree_par"?: string | null,"date_debut"?: string,"date_fin"?: string | null,"departement_id"?: number | null,"id"?: string,"niveau": Database["public"]['Enums']["niveau_bureau"],"poste_id": number,"profil_id": string,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"cree_par"?: string | null,"date_debut"?: string,"date_fin"?: string | null,"departement_id"?: number | null,"id"?: string,"niveau"?: Database["public"]['Enums']["niveau_bureau"],"poste_id"?: number,"profil_id"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "mandats_bureau_cree_par_fkey"
      columns: ["cree_par"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mandats_bureau_departement_id_fkey"
      columns: ["departement_id"]
isOneToOne: false
      referencedRelation: "departements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mandats_bureau_poste_id_fkey"
      columns: ["poste_id"]
isOneToOne: false
      referencedRelation: "postes"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "mandats_bureau_profil_id_fkey"
      columns: ["profil_id"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    }
                  ]
                },"paiements": {
                  Row: {
                    "confirme_le": string | null,"created_at": string,"donateur_email": string | null,"donateur_nom": string | null,"id": string,"mode_simulation": boolean,"montant_fcfa": number,"nb_mois": number | null,"profil_id": string | null,"reference_fedapay": string | null,"statut": Database["public"]['Enums']["statut_paiement"],"type": Database["public"]['Enums']["type_paiement"],"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "confirme_le"?: string | null,"created_at"?: string,"donateur_email"?: string | null,"donateur_nom"?: string | null,"id"?: string,"mode_simulation"?: boolean,"montant_fcfa": number,"nb_mois"?: number | null,"profil_id"?: string | null,"reference_fedapay"?: string | null,"statut"?: Database["public"]['Enums']["statut_paiement"],"type": Database["public"]['Enums']["type_paiement"],"updated_at"?: string
                  }
                  Update: {
                    "confirme_le"?: string | null,"created_at"?: string,"donateur_email"?: string | null,"donateur_nom"?: string | null,"id"?: string,"mode_simulation"?: boolean,"montant_fcfa"?: number,"nb_mois"?: number | null,"profil_id"?: string | null,"reference_fedapay"?: string | null,"statut"?: Database["public"]['Enums']["statut_paiement"],"type"?: Database["public"]['Enums']["type_paiement"],"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "paiements_profil_id_fkey"
      columns: ["profil_id"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    }
                  ]
                },"parametres": {
                  Row: {
                    "cle": string,"description": string | null,"publique": boolean,"updated_at": string,"valeur": NonNullable<Json>
                  }
                  ComputedFields: never
                  Insert: {
                    "cle": string,"description"?: string | null,"publique"?: boolean,"updated_at"?: string,"valeur": NonNullable<Json>
                  }
                  Update: {
                    "cle"?: string,"description"?: string | null,"publique"?: boolean,"updated_at"?: string,"valeur"?: NonNullable<Json>
                  }
                  Relationships: [
                    
                  ]
                },"petition_signatures": {
                  Row: {
                    "id": string,"petition_id": number,"profil_id": string,"signe_le": string
                  }
                  ComputedFields: never
                  Insert: {
                    "id"?: string,"petition_id": number,"profil_id": string,"signe_le"?: string
                  }
                  Update: {
                    "id"?: string,"petition_id"?: number,"profil_id"?: string,"signe_le"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "petition_signatures_petition_id_fkey"
      columns: ["petition_id"]
isOneToOne: false
      referencedRelation: "petitions"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "petition_signatures_profil_id_fkey"
      columns: ["profil_id"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    }
                  ]
                },"petitions": {
                  Row: {
                    "active": boolean,"created_at": string,"id": number,"publiee_le": string | null,"texte": string,"titre": string,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "active"?: boolean,"created_at"?: string,"id"?: never,"publiee_le"?: string | null,"texte": string,"titre": string,"updated_at"?: string
                  }
                  Update: {
                    "active"?: boolean,"created_at"?: string,"id"?: never,"publiee_le"?: string | null,"texte"?: string,"titre"?: string,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"postes": {
                  Row: {
                    "actif": boolean,"confere_pouvoir": boolean,"created_at": string,"id": number,"libelle": string,"niveaux": (Database["public"]['Enums']["niveau_bureau"])[],"ordre": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "actif"?: boolean,"confere_pouvoir"?: boolean,"created_at"?: string,"id"?: never,"libelle": string,"niveaux"?: (Database["public"]['Enums']["niveau_bureau"])[],"ordre"?: number,"updated_at"?: string
                  }
                  Update: {
                    "actif"?: boolean,"confere_pouvoir"?: boolean,"created_at"?: string,"id"?: never,"libelle"?: string,"niveaux"?: (Database["public"]['Enums']["niveau_bureau"])[],"ordre"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    
                  ]
                },"profils": {
                  Row: {
                    "commune_id": number,"created_at": string,"departement_id": number,"email": string,"etablissement": string | null,"id": string,"matricule": string | null,"motif_rejet": string | null,"motif_suspension": string | null,"nom": string,"notes_admin": string | null,"perimetre_departement_id": number | null,"photo_path": string | null,"prenom": string,"profession": string | null,"role": Database["public"]['Enums']["role_type"],"signature_path": string | null,"statut": Database["public"]['Enums']["statut_membre"],"telephone": string,"updated_at": string,"valide_le": string | null,"valide_par": string | null
                  }
                  ComputedFields: never
                  Insert: {
                    "commune_id": number,"created_at"?: string,"departement_id": number,"email": string,"etablissement"?: string | null,"id": string,"matricule"?: string | null,"motif_rejet"?: string | null,"motif_suspension"?: string | null,"nom": string,"notes_admin"?: string | null,"perimetre_departement_id"?: number | null,"photo_path"?: string | null,"prenom": string,"profession"?: string | null,"role"?: Database["public"]['Enums']["role_type"],"signature_path"?: string | null,"statut"?: Database["public"]['Enums']["statut_membre"],"telephone": string,"updated_at"?: string,"valide_le"?: string | null,"valide_par"?: string | null
                  }
                  Update: {
                    "commune_id"?: number,"created_at"?: string,"departement_id"?: number,"email"?: string,"etablissement"?: string | null,"id"?: string,"matricule"?: string | null,"motif_rejet"?: string | null,"motif_suspension"?: string | null,"nom"?: string,"notes_admin"?: string | null,"perimetre_departement_id"?: number | null,"photo_path"?: string | null,"prenom"?: string,"profession"?: string | null,"role"?: Database["public"]['Enums']["role_type"],"signature_path"?: string | null,"statut"?: Database["public"]['Enums']["statut_membre"],"telephone"?: string,"updated_at"?: string,"valide_le"?: string | null,"valide_par"?: string | null
                  }
                  Relationships: [
                    {
      foreignKeyName: "profils_commune_departement_fk"
      columns: ["commune_id","departement_id"]
isOneToOne: false
      referencedRelation: "communes"
      referencedColumns: ["id","departement_id"]
    },{
      foreignKeyName: "profils_perimetre_departement_id_fkey"
      columns: ["perimetre_departement_id"]
isOneToOne: false
      referencedRelation: "departements"
      referencedColumns: ["id"]
    },{
      foreignKeyName: "profils_valide_par_fkey"
      columns: ["valide_par"]
isOneToOne: false
      referencedRelation: "profils"
      referencedColumns: ["id"]
    }
                  ]
                },"quittance_envois": {
                  Row: {
                    "created_at": string,"derniere_erreur": string | null,"envoye_le": string | null,"quittance_id": string,"reserve_le": string | null,"statut": string,"tentatives": number,"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "created_at"?: string,"derniere_erreur"?: string | null,"envoye_le"?: string | null,"quittance_id": string,"reserve_le"?: string | null,"statut"?: string,"tentatives"?: number,"updated_at"?: string
                  }
                  Update: {
                    "created_at"?: string,"derniere_erreur"?: string | null,"envoye_le"?: string | null,"quittance_id"?: string,"reserve_le"?: string | null,"statut"?: string,"tentatives"?: number,"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "quittance_envois_quittance_id_fkey"
      columns: ["quittance_id"]
isOneToOne: true
      referencedRelation: "quittances"
      referencedColumns: ["id"]
    }
                  ]
                },"quittances": {
                  Row: {
                    "annee": number,"beneficiaire_email": string | null,"beneficiaire_nom": string,"code_verification": string,"created_at": string,"emise_le": string,"id": string,"mode_simulation": boolean,"montant_fcfa": number,"numero": string,"paiement_id": string,"pdf_path": string | null,"sequence": number,"type": Database["public"]['Enums']["type_paiement"],"updated_at": string
                  }
                  ComputedFields: never
                  Insert: {
                    "annee": number,"beneficiaire_email"?: string | null,"beneficiaire_nom": string,"code_verification": string,"created_at"?: string,"emise_le": string,"id"?: string,"mode_simulation": boolean,"montant_fcfa": number,"numero": string,"paiement_id": string,"pdf_path"?: string | null,"sequence": number,"type": Database["public"]['Enums']["type_paiement"],"updated_at"?: string
                  }
                  Update: {
                    "annee"?: number,"beneficiaire_email"?: string | null,"beneficiaire_nom"?: string,"code_verification"?: string,"created_at"?: string,"emise_le"?: string,"id"?: string,"mode_simulation"?: boolean,"montant_fcfa"?: number,"numero"?: string,"paiement_id"?: string,"pdf_path"?: string | null,"sequence"?: number,"type"?: Database["public"]['Enums']["type_paiement"],"updated_at"?: string
                  }
                  Relationships: [
                    {
      foreignKeyName: "quittances_paiement_id_fkey"
      columns: ["paiement_id"]
isOneToOne: true
      referencedRelation: "paiements"
      referencedColumns: ["id"]
    }
                  ]
                }
          }
          Views: {
            [_ in never]: never
          }
          Functions: {
            "actualite_chemin_valide":
{ Args: { "p_chemin": string,"p_type": Database["public"]['Enums']["type_media"] }; Returns: boolean
                           },
"actualite_video_url_valide":
{ Args: { "p_type": Database["public"]['Enums']["type_media"],"p_url": string }; Returns: boolean
                           },
"annonce_lien_valide":
{ Args: { "p_lien": string }; Returns: boolean
                           },
"arrieres_bloquent_reactivation":
{ Args: { "p_profil": string }; Returns: boolean
                           },
"calculer_situation_cotisation":
{ Args: { "p_dernier": string,"p_mois_courant": string }; Returns: {
              "mois_impayes": number,"situation": Database["public"]['Enums']["situation_cotisation"]
            }[]
                           },
"confirmer_paiement":
{ Args: { "p_devise": string,"p_montant": number,"p_reference": string }; Returns: string
                           },
"constater_pertes_membre_actif":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"creer_paiement_cotisation":
{ Args: { "p_nb_mois": number,"p_profil": string }; Returns: string
                           },
"creer_paiement_inscription":
{ Args: { "p_profil": string }; Returns: string
                           },
"est_admin_national":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"est_membre_valide":
{ Args: Record<PropertyKey, never>; Returns: boolean
                           },
"ma_situation_cotisation":
{ Args: Record<PropertyKey, never>; Returns: {
              "dernier_mois_couvert": string,"mois_impayes": number,"situation": Database["public"]['Enums']["situation_cotisation"]
            }[]
                           },
"obtenir_carte_membre":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"paiement_inscription_confirme":
{ Args: { "p_profil": string }; Returns: boolean
                           },
"perimetre_admin_departement":
{ Args: Record<PropertyKey, never>; Returns: number
                           },
"petitions_publiques":
{ Args: Record<PropertyKey, never>; Returns: {
              "active": boolean,"id": number,"nb_signatures": number,"publiee_le": string,"signee": boolean,"texte": string,"titre": string
            }[]
                           },
"peut_gerer_profil":
{ Args: { "p_cible": string }; Returns: boolean
                           },
"quittance_cle_controle":
{ Args: { "p_aaaamm": string,"p_sequence": number,"p_type": Database["public"]['Enums']["type_paiement"] }; Returns: string
                           },
"quittance_numero_valide":
{ Args: { "p_numero": string }; Returns: boolean
                           },
"quittances_generer_code":
{ Args: Record<PropertyKey, never>; Returns: string
                           },
"recalculer_role":
{ Args: { "p_profil_id": string }; Returns: undefined
                           },
"renouveler_adhesion":
{ Args: Record<PropertyKey, never>; Returns: {
              "adhesion_id": string,"debut": string,"fin": string
            }[]
                           },
"reserver_envois_quittance":
{ Args: { "p_avec_simulation"?: boolean,"p_limite"?: number,"p_reference"?: string }; Returns: {
              "annee": number,"beneficiaire_email": string,"beneficiaire_nom": string,"code_verification": string,"emise_le": string,"mode_simulation": boolean,"montant_fcfa": number,"numero": string,"quittance_id": string,"sequence": number,"tentatives": number,"type": Database["public"]['Enums']["type_paiement"]
            }[]
                           },
"signer_petition":
{ Args: { "p_petition_id": number }; Returns: boolean
                           },
"situation_cotisation_membre":
{ Args: { "p_profil": string }; Returns: {
              "dernier_mois_couvert": string,"mois_impayes": number,"situation": Database["public"]['Enums']["situation_cotisation"]
            }[]
                           },
"situations_cotisation_admin":
{ Args: Record<PropertyKey, never>; Returns: {
              "dernier_mois_couvert": string,"mois_impayes": number,"profil_id": string,"situation": Database["public"]['Enums']["situation_cotisation"]
            }[]
                           },
"terminer_envoi_quittance":
{ Args: { "p_erreur"?: string,"p_quittance_id": string,"p_succes": boolean }; Returns: boolean
                           },
"verifier_carte_membre":
{ Args: { "p_code": string }; Returns: {
              "departement_nom": string,"etat": string,"membre_matricule": string,"membre_nom": string,"membre_prenom": string,"valable_jusqu": string
            }[]
                           }
          }
          Enums: {
            "action_admin": "validation"|"rejet"|"suspension"|"reactivation"|"reouverture"|"changement_role"|"mandat_cree"|"mandat_termine"|"mandat_modifie"|"paiement_confirme"|"paiement_expire"|"paiement_confirmation_tardive"|"perte_membre_actif","niveau_bureau": "departemental"|"national","role_type": "admin_national"|"admin_departement"|"membre","rubrique_contenu": "actualite"|"realisation","situation_cotisation": "sans_cotisation"|"a_jour"|"a_regulariser"|"en_retard"|"en_retard_prolonge","statut_membre": "en_attente"|"valide"|"rejete"|"suspendu","statut_paiement": "en_attente"|"confirme"|"echoue"|"annule","type_adhesion": "inscription"|"renouvellement","type_media": "texte"|"image"|"video"|"document","type_paiement": "inscription"|"renouvellement"|"don"|"cotisation"
          }
          CompositeTypes: {
            [_ in never]: never
          }
        }
}

type DatabaseWithoutInternals = Omit<Database, '__InternalSupabase'>

type DefaultSchema = DatabaseWithoutInternals[Extract<keyof Database, "public">]

export type Tables<
  DefaultSchemaTableNameOrOptions extends
    | keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
        DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? (DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"] &
      DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Views"])[TableName] extends {
      Row: infer R
    }
    ? R
    : never
  : DefaultSchemaTableNameOrOptions extends keyof (DefaultSchema["Tables"] & DefaultSchema["Views"])
  ? (DefaultSchema["Tables"] & DefaultSchema["Views"])[DefaultSchemaTableNameOrOptions] extends {
      Row: infer R
    }
    ? R
    : never
  : never

export type TablesInsert<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Insert: infer I
    }
    ? I
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Insert: infer I
    }
    ? I
    : never
  : never

export type TablesUpdate<
  DefaultSchemaTableNameOrOptions extends
    | keyof DefaultSchema["Tables"]
    | { schema: keyof DatabaseWithoutInternals },
  TableName extends DefaultSchemaTableNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"]
    : never = never
> = DefaultSchemaTableNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaTableNameOrOptions["schema"]]["Tables"][TableName] extends {
      Update: infer U
    }
    ? U
    : never
  : DefaultSchemaTableNameOrOptions extends keyof DefaultSchema["Tables"]
  ? DefaultSchema["Tables"][DefaultSchemaTableNameOrOptions] extends {
      Update: infer U
    }
    ? U
    : never
  : never

export type Enums<
  DefaultSchemaEnumNameOrOptions extends
    | keyof DefaultSchema["Enums"]
    | { schema: keyof DatabaseWithoutInternals },
  EnumName extends DefaultSchemaEnumNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"]
    : never = never
> = DefaultSchemaEnumNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[DefaultSchemaEnumNameOrOptions["schema"]]["Enums"][EnumName]
  : DefaultSchemaEnumNameOrOptions extends keyof DefaultSchema["Enums"]
  ? DefaultSchema["Enums"][DefaultSchemaEnumNameOrOptions]
  : never

export type CompositeTypes<
  PublicCompositeTypeNameOrOptions extends
    | keyof DefaultSchema["CompositeTypes"]
    | { schema: keyof DatabaseWithoutInternals },
  CompositeTypeName extends PublicCompositeTypeNameOrOptions extends {
    schema: keyof DatabaseWithoutInternals
  }
    ? keyof DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"]
    : never = never
> = PublicCompositeTypeNameOrOptions extends { schema: keyof DatabaseWithoutInternals }
  ? DatabaseWithoutInternals[PublicCompositeTypeNameOrOptions["schema"]]["CompositeTypes"][CompositeTypeName]
  : PublicCompositeTypeNameOrOptions extends keyof DefaultSchema["CompositeTypes"]
  ? DefaultSchema["CompositeTypes"][PublicCompositeTypeNameOrOptions]
  : never

export const Constants = {
  "graphql_public": {
          Enums: {
            
          }
        },"public": {
          Enums: {
            "action_admin": ["validation", "rejet", "suspension", "reactivation", "reouverture", "changement_role", "mandat_cree", "mandat_termine", "mandat_modifie", "paiement_confirme", "paiement_expire", "paiement_confirmation_tardive", "perte_membre_actif"],"niveau_bureau": ["departemental", "national"],"role_type": ["admin_national", "admin_departement", "membre"],"rubrique_contenu": ["actualite", "realisation"],"situation_cotisation": ["sans_cotisation", "a_jour", "a_regulariser", "en_retard", "en_retard_prolonge"],"statut_membre": ["en_attente", "valide", "rejete", "suspendu"],"statut_paiement": ["en_attente", "confirme", "echoue", "annule"],"type_adhesion": ["inscription", "renouvellement"],"type_media": ["texte", "image", "video", "document"],"type_paiement": ["inscription", "renouvellement", "don", "cotisation"]
          }
        }
} as const
